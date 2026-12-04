/****** Object:  StoredProcedure [dbo].[USP_Get_User_Deposit_History]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Procedure : USP_Get_User_Deposit_History
--
-- Purpose:
--   Resolves the calling user from their session token (or refresh token),
--   then returns their deposit/transaction history by calling
--   dbo.UFN_Get_User_Deposit_History(@userid) and merging its JSON output
--   into the standard {Status, Message, ...} envelope used across these
--   procedures.
--
-- Caller contract (inputs):
--   @session_token  VARCHAR(500) - The caller's session token OR refresh
--                                  token (plaintext, as presented by the
--                                  client). Matched against the DECRYPTED
--                                  session_token / refresh_token columns in
--                                  Payo_User_Sessions to resolve which user
--                                  is calling. Must belong to an active
--                                  session (Payo_User_Sessions.is_active = 'A')
--                                  linked to an active registered user
--                                  (Payo_Users_Registration.isactive = 'A').
--
-- Output:
--   A single JSON object.
--     - On success: Status = 200, Message = 'Success', plus the merged
--       fields from the function (Full_Name, Mobile_Number, Wallet_ID,
--       Available_Balance, TotalRecords, Transactions).
--     - On failure: Status is 401/500 with only a Message (no data fields).
--
-- HTTP-style status code convention (same as USP_Admin_Deposit_Approval):
--   200 - Success                lookup completed (even if TotalRecords = 0
--                                 -- see note below on why that's still 200).
--   401 - Unauthorized            the session token is missing, blank, or
--                                 does not resolve (via either the
--                                 session_token or refresh_token column) to
--                                 an active session belonging to an active
--                                 user. This code is reserved specifically
--                                 for authentication failures.
--   500 - Internal Server Error   an unexpected SQL exception was raised
--                                 and was caught by the CATCH block below.
--
--   NOTE: There is deliberately NO 404 in this procedure (see change-log
--   item 3 below for why one was removed rather than kept).
--
-- NOTE on 200 vs "not found":
--   Once a session token resolves to a userid at all, that userid is --
--   by construction of the resolving query -- guaranteed to belong to an
--   active, registered user (the JOIN already requires r.isactive = 'A').
--   A user who exists but has zero deposit records is a normal, successful
--   "no history yet" result: 200, with TotalRecords = 0 and an empty/null
--   Transactions array -- not an error of any kind.
-- =============================================================================
-- CHANGE LOG (this revision)
-- =============================================================================
--  1. BUG FIX -- wrong status on invalid/expired session: was reported as
--     400 Bad Request ("User Not Found"), contradicting this procedure's
--     own convention that 401 is reserved for authentication failures.
--     An unresolvable/expired/invalid token IS an auth failure -- the
--     input's shape was fine, the credential just didn't check out.
--     Changed to 401 Unauthorized ("Session Expired").
--  2. BUG FIX -- non-deterministic @userid resolution: the resolving
--     SELECT had no TOP 1 / ORDER BY, so if more than one session row
--     ever matched the WHERE clause, SQL Server could pick an arbitrary
--     one non-deterministically. Added TOP (1) with
--     ORDER BY s.session_id DESC so the MOST RECENT matching session
--     always wins, deterministically. *** PLEASE CONFIRM ***
--     session_id is the correct "most recent" tiebreaker column for
--     Payo_User_Sessions (swap for created_on DESC if that's more
--     appropriate in the real schema).
--  3. BUG FIX -- removed dead/unreachable Step 2 recheck: it re-queried
--     Payo_Users_Registration to confirm the resolved @userid is active,
--     returning 404 if not. But @userid is ONLY EVER populated (Step 1)
--     by a query that already requires r.isactive = 'A' in its own JOIN
--     -- so by the time Step 2 ran, that condition was already guaranteed
--     true and the check could never fail. Removed as unreachable code
--     left over from an earlier @userid-input version of this procedure,
--     where it WAS load-bearing (a raw @userid could belong to anyone).
--  4. Rewrote header comments (Purpose/Input/Output/status table) which
--     still described the OLD @userid-input contract and a 404 case that
--     no longer applies -- stale docs are worse than no docs.
--  5. Removed leftover commented-out debug line
--     (`--select * from Payo_User_Sessions with (nolock)`).
--  6. Moved input normalization (LTRIM/RTRIM/ISNULL on @session_token)
--     to run INSIDE BEGIN TRY, matching the convention in
--     USP_Admin_Deposit_Approval, instead of running before it.
--  7. Added SET ANSI_NULLS ON / SET QUOTED_IDENTIFIER ON ahead of the
--     procedure, matching the convention already used in
--     USP_Admin_Deposit_Approval, for consistency across the codebase.
--  8. Normalized declaration style: uppercase DECLARE/BIGINT (was
--     lowercase `declare @userid bigint`), and grouped all declarations
--     together in one ordered block (config/secrets, error-accumulator
--     state, resolved-identity state, SQL error diagnostics).
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_Get_User_Deposit_History]
    @session_token VARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;

    ----------------------------------------------------------------------
    -- Variable declarations
    ----------------------------------------------------------------------

    -- Symmetric-key passphrase used with DecryptByPassPhrase() to decrypt
    -- the encrypted session_token / refresh_token columns for comparison
    -- against the plaintext token supplied by the caller. NOTE: same
    -- pre-existing hard-coded-secret concern as USP_Admin_Deposit_Approval;
    -- out of scope for this fix but worth flagging to the team.
    DECLARE @PassPhrase     VARCHAR(100) = 'Key';

    -- Accumulate at most one validation/lookup error as we go. As soon as
    -- @ErrorMsg is non-NULL, every subsequent step below is skipped (each
    -- is gated behind "IF @ErrorMsg IS NULL"), so only the FIRST problem
    -- encountered is ever reported back to the caller.
    DECLARE @ErrorMsg       VARCHAR(500)  = NULL;
    DECLARE @StatusCode     INT           = NULL;

    -- Resolved from the session token (Step 1 below).
    DECLARE @userid         BIGINT        = NULL;

    -- Holds the JSON string returned by the underlying function (Step 2).
    DECLARE @FunctionResult NVARCHAR(MAX);

    -- Standard SQL Server error-diagnostic variables, populated in the
    -- CATCH block from the built-in ERROR_*() functions.
    DECLARE @ErrNumber      INT;
    DECLARE @ErrSeverity    INT;
    DECLARE @ErrState       INT;
    DECLARE @ErrLine        INT;
    DECLARE @ErrMessage     NVARCHAR(4000);

    BEGIN TRY

        ------------------------------------------------------------------
        -- STEP 0: Normalize input.
        ------------------------------------------------------------------
        SET @session_token = LTRIM(RTRIM(ISNULL(@session_token, '')));

        ------------------------------------------------------------------
        -- STEP 1: Resolve the calling user from their session token.
        -- Blank token -> 401 immediately. Otherwise, match the plaintext
        -- token against EITHER the decrypted session_token OR the
        -- decrypted refresh_token column (a caller may legitimately
        -- present either), requiring an active session AND an active
        -- registered user. TOP (1) + ORDER BY guarantees a deterministic
        -- pick if more than one row somehow matches (bug fix #2). If
        -- nothing matches at all, that's also 401 -- an invalid or
        -- expired credential is an authentication failure, not a
        -- malformed request (bug fix #1).
        ------------------------------------------------------------------
        IF @session_token = ''
        BEGIN
            SET @StatusCode = 401;              -- 401 Unauthorized: no/blank session token
            SET @ErrorMsg   = 'Session Expired';
        END

        IF @ErrorMsg IS NULL
        BEGIN
            SELECT TOP (1) @userid = r.userid
            FROM   Payo_User_Sessions s WITH (NOLOCK)
            INNER JOIN Payo_Users_Registration r WITH (NOLOCK)
                    ON r.userid = s.user_id
            WHERE  (
                        CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, s.session_token)) = @session_token
                     OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, s.refresh_token))  = @session_token
                   )
              AND  s.is_active = 'A'
              AND  r.isactive  = 'A'  and Expiers_at > GETDATE()
            ORDER BY s.session_id DESC;   -- deterministic pick: most recent matching session (confirm column -- see change-log #2)

            IF @userid IS NULL
            BEGIN
                SET @StatusCode = 401;          -- 401 Unauthorized: token didn't resolve to an active session/user
                SET @ErrorMsg   = 'Session Expired';
            END
        END

        ------------------------------------------------------------------
        -- Early exit: session resolution failed above.
        -- (No separate "user not found" step follows -- see the NOTE in
        -- the header on why that check was removed as dead code.)
        ------------------------------------------------------------------
        IF @ErrorMsg IS NOT NULL
        BEGIN
            SELECT (
                SELECT
                    @StatusCode AS Status,
                    @ErrorMsg   AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        ------------------------------------------------------------------
        -- STEP 2: Call the function and merge its JSON into the standard
        -- {Status, Message, ...} envelope.
        --
        -- OPENJSON(...) WITH (...) is used here (rather than string-
        -- concatenating @FunctionResult into a hand-built JSON string) so
        -- that each field is properly typed and re-escaped by FOR JSON --
        -- concatenating raw JSON text directly into another JSON string
        -- is fragile and easy to corrupt if any field ever contains a
        -- character that needs escaping. JSON_QUERY() is used specifically
        -- on Transactions so it's re-embedded as a nested JSON array
        -- rather than being double-escaped into a JSON string value.
        ------------------------------------------------------------------
        SET @FunctionResult = dbo.UFN_Get_User_Deposit_History(@userid);

        SELECT (
            SELECT
                200                          AS Status,
                'Success'                    AS Message,
                j.Full_Name,
                j.Mobile_Number,
                j.Wallet_ID,
                j.Available_Balance,
                j.TotalRecords,
                JSON_QUERY(j.Transactions)   AS Transactions
            FROM OPENJSON(@FunctionResult)
            WITH (
                Full_Name         VARCHAR(200)   '$.Full_Name',
                Mobile_Number     VARCHAR(300)   '$.Mobile_Number',
                Wallet_ID         VARCHAR(200)   '$.Wallet_ID',
                Available_Balance VARCHAR(50)    '$.Available_Balance',
                TotalRecords      INT            '$.TotalRecords',
                Transactions      NVARCHAR(MAX)  '$.Transactions' AS JSON
            ) j
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH

        SELECT
            @ErrNumber   = ERROR_NUMBER(),
            @ErrSeverity = ERROR_SEVERITY(),
            @ErrState    = ERROR_STATE(),
            @ErrLine     = ERROR_LINE(),
            @ErrMessage  = ERROR_MESSAGE();

        SELECT (
            SELECT
                500         AS Status,
                @ErrMessage AS Message,
                @ErrNumber  AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH

END
GO
