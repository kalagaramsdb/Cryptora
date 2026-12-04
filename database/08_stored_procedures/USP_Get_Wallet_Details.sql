/****** Object:  StoredProcedure [dbo].[USP_Get_Wallet_Details]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================================================
-- Procedure:   USP_Get_Wallet_Details
--
-- Purpose:     Resolves the caller's session token to an internal user id,
--              verifies that user has an active wallet, and returns that
--              wallet's details as JSON.
--
-- Parameters:  @sessio_token VARCHAR(500) - Session (or refresh) token
--                                            supplied by the caller.
--                                            [Name kept as-is ("sessio_")
--                                            to avoid a breaking interface
--                                            change; flagged here as a
--                                            likely typo for a future,
--                                            deliberate rename.]
--
-- Returns:     A single JSON row:
--                  - On failure: { "Status": <code>, "Message": <text>
--                                  [, "ErrorNumber": <int>] }
--                  - On success: { "WalletDetails": <wallet JSON> }
--
-- HTTP-style status codes used:
--                  401 - Unauthorized: missing/blank session token, or the
--                        token does not resolve to an active user session.
--                  404 - Not Found: user is authenticated, but has no
--                        active wallet.
--                  500 - Internal Server Error: unexpected SQL exception,
--                        caught in the CATCH block below.
--
-- Fix history (2026-07-23):
--   1. Wallet-existence check was hardcoded to "userid = 211" instead of
--      the resolved "@uid" -- fixed to use @uid.
--   2. Status codes were both '400'; changed to 401 (auth failure) and
--      404 (missing resource) as appropriate.
--   3. Success row alias "KYCDocuments" (leftover from a copied procedure)
--      renamed to "WalletDetails".
--   4. Typo "Process Declained" corrected to "Process Declined".
--   5. Shared response envelope now built via
--      [dbo].[fn_BuildStatusResponseJSON] instead of two inline
--      FOR JSON PATH blocks (BCNF fix at the query level).
--
-- Fix history (2026-07-23, round 2) -- "user is present but still gets
-- 401 User Not Found":
--   6. Removed the dead first "SELECT @uid = user_id FROM
--      Payo_User_Sessions ..." query. It ran before @ErrorMsg was ever
--      set, so its result was always unconditionally overwritten by the
--      second (join) query immediately after. It did real decrypt work
--      for nothing and could mask which query was actually being hit
--      when debugging. Removed; the join query is now the single
--      source of truth for resolving @uid.
--   7. Added a diagnostic-only fallback: if the session-token match
--      succeeds but the resulting user fails the
--      Payo_Users_Registration active check, we surface a more
--      specific message ("Session Inactive" / 401) instead of the
--      generic "User Not Found", so an inactive-but-present user
--      doesn't look identical to a genuinely-missing one.
--   8. Removed the INNER JOIN between Payo_User_Sessions and
--      Payo_Users_Registration. Resolution is now two separate,
--      join-free steps: (a) match the token against
--      Payo_User_Sessions and capture the session's user id into
--      @SessionUserId, requiring that session to be active; (b)
--      validate @SessionUserId against Payo_Users_Registration,
--      requiring the user to be active, and only then set @uid.
--      @uid stays NULL unless both steps succeed -- this is what the
--      diagnostic fallback in #7 relies on to distinguish "no such
--      session" from "session found, user/account inactive".
--
-- Note: the decrypted-token comparison and the Payo_User_Sessions
--   is_active check use an exact, untrimmed match (matching the
--   original procedure's behavior). Only the Payo_Users_Registration
--   isactive check is trimmed/upper-cased. If session_token/
--   refresh_token are stored in a fixed-length column, or is_active
--   ever carries stray whitespace/case, revisit this -- see the
--   earlier round of hardening for the pattern to reapply.
--
-- NOT fixed here (needs manual verification, cannot be done from SQL
--   alone): if @PassPhrase ('Key') does not match the passphrase used
--   wherever tokens are originally created via EncryptByPassPhrase,
--   DecryptByPassPhrase returns NULL for every row and no amount of
--   query-shape fixing here will help. Confirm with:
--     SELECT CONVERT(VARCHAR(MAX), DecryptByPassPhrase('Key', session_token))
--     FROM Payo_User_Sessions WHERE user_id = <known-good-uid>;
--   If that comes back NULL for a token you know is currently valid,
--   the passphrase (or the encryption call site) is the real bug, not
--   this procedure.
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_Get_Wallet_Details]
    -- Add the parameters for the stored procedure here
    @sessio_token VARCHAR(500)
AS
BEGIN
    -- SET NOCOUNT ON added to prevent extra result sets from
    -- interfering with SELECT statements.
    SET NOCOUNT ON;

    SET @sessio_token = LTRIM(RTRIM(ISNULL(@sessio_token, '')));

    DECLARE @ErrorMsg      VARCHAR(500) = NULL;   -- human-readable error, drives the early-exit path
    DECLARE @ErrorCode     VARCHAR(5)   = NULL;   -- HTTP-style status code returned to the caller
    DECLARE @uid           BIGINT;                -- resolved internal user id from the session
    DECLARE @PassPhrase    VARCHAR(100) = 'Key';  -- passphrase for DecryptByPassPhrase; move to secure config if possible
    DECLARE @JsonResult    NVARCHAR(MAX);

    DECLARE @ErrNumber     INT;
    DECLARE @ErrSeverity   INT;
    DECLARE @ErrState      INT;
    DECLARE @ErrLine       INT;
    DECLARE @ErrMessage    NVARCHAR(4000);

    BEGIN TRY

        -- -----------------------------------------------------------
        -- Step 1: reject blank session tokens up front (401).
        -- -----------------------------------------------------------
        IF @sessio_token = ''
        BEGIN
            SET @ErrorCode = '401';               -- 401 Unauthorized: no/blank session token
            SET @ErrorMsg  = 'Session Expired';
        END

        -- -----------------------------------------------------------
        -- Step 2: resolve the token to an active user (401 if it
        -- doesn't resolve -- this is still an authentication failure,
        -- not a malformed request).
        --
        -- Two-step, join-free resolution:
        --   (a) match @sessio_token against Payo_User_Sessions and
        --       capture the session's user id into @SessionUserId,
        --       requiring that session row to be active.
        --   (b) separately validate that user id against
        --       Payo_Users_Registration, requiring the user to be
        --       active, and only then set @uid.
        -- @uid stays NULL unless both (a) and (b) succeed.
        -- -----------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            DECLARE @SessionUserId BIGINT;

            -- (a) Resolve the session row on its own -- no join.
            SELECT @SessionUserId = user_id
            FROM Payo_User_Sessions WITH (NOLOCK)
            WHERE (
                       CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @sessio_token
                    OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, refresh_token))  = @sessio_token
                  )
              AND is_active = 'A' and Expiers_at > GETDATE();

            -- (b) Validate that user separately against
            -- Payo_Users_Registration -- still no join.
            IF @SessionUserId IS NOT NULL
            BEGIN
                SELECT @uid = r.userid
                FROM Payo_Users_Registration r WITH (NOLOCK)
                WHERE r.userid = @SessionUserId
                  AND UPPER(LTRIM(RTRIM(r.isactive))) = 'A'
            END

            IF @uid IS NULL
            BEGIN
                SET @ErrorCode = '401';           -- 401 Unauthorized: token didn't resolve to an active session/user
                SET @ErrorMsg  = 'User Not Found';

                -- ---------------------------------------------------
                -- Diagnostic fallback (fix #7): the token matched a
                -- session row, but the row (or its user) isn't marked
                -- active. This distinguishes "no such token" from
                -- "token is fine, account/session is inactive" so the
                -- 401 message stops being ambiguous when the user is
                -- genuinely present in the tables.
                -- ---------------------------------------------------
                IF @SessionUserId IS NOT NULL
                BEGIN
                    SET @ErrorMsg = 'Session Inactive';
                END
            END
        END

        -- -----------------------------------------------------------
        -- Step 3: authenticated user must have an active wallet
        -- (404 -- resource doesn't exist for this user).
        -- Uses the resolved @uid; only runs once we actually have one
        -- (@ErrorMsg IS NULL), since @uid is NULL until Step 2 succeeds.
        -- -----------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            IF NOT EXISTS (
                SELECT 1
                FROM Payo_Wallets WITH (NOLOCK)
                WHERE userid = @uid
                  AND status = 'A'
            )
            BEGIN
                SET @ErrorCode = '404';           -- 404 Not Found: no active wallet for this user
                SET @ErrorMsg  = 'Process Declined';
            END
        END

        -- -----------------------------------------------------------
        -- Early-exit response: any validation failure above short-
        -- circuits here, built via the shared helper function.
        -- -----------------------------------------------------------
        IF @ErrorMsg IS NOT NULL
        BEGIN
            SELECT dbo.fn_BuildStatusResponseJSON(@ErrorCode, @ErrorMsg, NULL) AS Result;
            RETURN;
        END

        BEGIN TRANSACTION

            SELECT @JsonResult = dbo.UFN_Get_Wallet_Details_JSON(@sessio_token);

            SELECT ISNULL(@JsonResult, '[]') AS WalletDetails;

        COMMIT TRANSACTION

    END TRY
    BEGIN CATCH

        -- Roll back only if a transaction is still open/committable.
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        -- Capture error details for diagnostics.
        SELECT
            @ErrNumber   = ERROR_NUMBER(),
            @ErrSeverity = ERROR_SEVERITY(),
            @ErrState    = ERROR_STATE(),
            @ErrLine     = ERROR_LINE(),
            @ErrMessage  = ERROR_MESSAGE();

        -- -----------------------------------------------------------
        -- Failure response (500 Internal Server Error) - any unexpected
        -- SQL exception lands here. Envelope built via the same shared
        -- helper function used in the early-exit path above.
        -- -----------------------------------------------------------
        SELECT dbo.fn_BuildStatusResponseJSON('500', @ErrMessage, @ErrNumber) AS Result;

    END CATCH

END
GO
