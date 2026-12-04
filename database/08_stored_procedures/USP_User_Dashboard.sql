/****** Object:  StoredProcedure [dbo].[USP_User_Dashboard]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Procedure:   USP_User_Dashboard
-- Purpose:     Validates a user's session token, resolves the underlying
--              user, and returns their dashboard data (profile, wallet,
--              transactions, KYC status) as a JSON payload.
-- Parameters:
--              @session_token VARCHAR(MAX) - The session/refresh token sent
--                                             by the client (encrypted match
--                                             is performed against stored,
--                                             encrypted token columns).
-- Returns:     A single-row result set containing JSON:
--              { "Status": <int>, "Message": "<string>", "Data": {...} }
--              on success, or
--              { "Status": <int>, "Message": "<string>" } on failure.
-- HTTP status code convention used:
--              400 - Bad Request      (no token supplied at all)
--              401 - Unauthorized     (token unknown / wrong / expired /
--                                      session flagged inactive)
--              403 - Forbidden        (session is valid, but the account
--                                      behind it no longer exists or is
--                                      inactive)
--              200 - OK               (success)
--              500 - Internal Server Error (unexpected failure)
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_User_Dashboard]
    @session_token VARCHAR(MAX)
AS
BEGIN
    -- SET NOCOUNT ON added to prevent extra result sets from
    -- interfering with SELECT statements.
    SET NOCOUNT ON;

    -- -------------------------------------------------------------------
    -- Variable declarations
    -- -------------------------------------------------------------------
    DECLARE @PassPhrase     VARCHAR(100) = 'Key';  -- Decryption passphrase for encrypted columns
    DECLARE @ErrorMsg       VARCHAR(500) = NULL;    -- Set when any validation step fails
    DECLARE @StatusCode     INT          = NULL;    -- HTTP-style status code to return
    DECLARE @uid            BIGINT       = NULL;    -- Resolved user_id from the session
    DECLARE @session_status VARCHAR(10)  = NULL;    -- is_active flag read back from the session row
    DECLARE @Json           NVARCHAR(MAX);          -- JSON payload from GetUserDetailsJson

    -- ---------------------------------------------------------------------
    -- STEP 1: Reject immediately if no token was supplied at all.
    --         This is a malformed request (no auth attempted), so it is
    --         treated as 400 Bad Request rather than 401 Unauthorized,
    --         which is reserved for a rejected/expired credential below.
    -- ---------------------------------------------------------------------
    IF @session_token IS NULL OR LTRIM(RTRIM(@session_token)) = ''
    BEGIN
        SET @ErrorMsg   = 'Session token is required';
        SET @StatusCode = 400;  -- 400 Bad Request: no credentials supplied
    END;

    -- ---------------------------------------------------------------------
    -- STEP 2: Resolve the session by matching the decrypted token against
    --         either the session_token or refresh_token column.
    --
    --         NOLOCK intentionally NOT used here: this is a security-
    --         sensitive lookup, and dirty reads could allow a session that
    --         is mid-update (e.g. being revoked) to be treated as valid.
    -- ---------------------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        SELECT TOP (1)
            @uid            = user_id,
            @session_status = is_active
        FROM Payo_User_Sessions
        WHERE (
                   CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @session_token
                OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, refresh_token)) = @session_token
              )
          AND is_active = 'A'
          AND Expiers_at > GETDATE();  -- NOTE: verify this column name (looks like a typo for
                                       -- "Expires_at") against the actual table definition.
                                       -- Left unchanged since it may genuinely be the column
                                       -- name in your schema - rename here only if confirmed.

        IF @uid IS NULL
        BEGIN
            -- No row matched at all -> token is unknown, wrong, or expired.
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;  -- 401 Unauthorized: token not found / expired
        END
        ELSE IF @session_status <> 'A'
        BEGIN
            -- Defensive double-check: even though the WHERE clause already
            -- filtered on is_active = 'A', we re-verify the value read
            -- back into @session_status, in case the query logic above
            -- ever changes and stops filtering by it directly.
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;  -- 401 Unauthorized: session row exists but is flagged inactive
        END
        ELSE IF NOT EXISTS (
            -- Confirm the user account behind this session still exists
            -- and is itself active (a session could still be valid even
            -- after its owning account was deactivated/deleted).
            SELECT 1
            FROM Payo_Users_Registration
            WHERE userid = @uid
              AND isactive = 'A'
        )
        BEGIN
            -- The session itself IS valid (we resolved a real @uid from an
            -- active, unexpired session row). This failure is NOT
            -- "who are you?" (401) - it's "we know who you are, but your
            -- account record is missing/deactivated", which is an
            -- authorization failure, not an authentication one.
            --
            -- *** BUG FIXED ***: a prior version of this procedure
            -- documented "status code corrected from 401 to 403" in a
            -- comment, but the code below still assigned 401, so the fix
            -- was never actually applied. Corrected to 403 here.
            SET @ErrorMsg   = 'User not found';
            SET @StatusCode = 403;  -- 403 Forbidden: identity confirmed, access denied
        END;
    END;

    -- ---------------------------------------------------------------------
    -- STEP 3: Short-circuit and return the error JSON if any
    --         validation step above failed.
    -- ---------------------------------------------------------------------
    IF @ErrorMsg IS NOT NULL
    BEGIN
        SELECT (
            SELECT
                @StatusCode AS Status,
                @ErrorMsg   AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

        RETURN;
    END;

    -- ---------------------------------------------------------------------
    -- STEP 4: Session and account are both valid - fetch the user's
    --         dashboard data and return it as a success payload.
    -- ---------------------------------------------------------------------
    BEGIN TRY
        SET @Json = dbo.GetUserDetailsJson(@uid, @PassPhrase);

        SELECT (
            SELECT
                200                              AS Status,
                'Success'                        AS Message,
                JSON_QUERY(ISNULL(@Json, '{}'))  AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END TRY
    BEGIN CATCH
        -- Defensive rollback: this procedure doesn't open its own
        -- transaction, but GetUserDetailsJson (or anything called in the
        -- future) might open one internally and fail mid-transaction.
        -- Keeping this here ensures nothing is left open in that scenario.
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        -- Widened from VARCHAR(500) to NVARCHAR(4000): ERROR_MESSAGE()
        -- can return up to 2048 characters, so a smaller size risked
        -- silently truncating diagnostic detail.
        DECLARE @CatchErrorMsg NVARCHAR(4000) = ERROR_MESSAGE();

        SELECT (
            SELECT
                500             AS Status,
                @CatchErrorMsg  AS Message
                -- 500 Internal Server Error: something failed unexpectedly
                -- while building the payload, as opposed to a client-side
                -- auth problem (400/401/403).
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END CATCH;
END
GO
