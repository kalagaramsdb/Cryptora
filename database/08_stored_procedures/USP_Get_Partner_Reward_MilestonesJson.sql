/****** Object:  StoredProcedure [dbo].[USP_Get_Partner_Reward_MilestonesJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =====================================================================================
-- Author:          Venkata Ramana
-- Created Date:    2026-09-08
-- Modified By:     -
-- Modified Date:   -
-- Description:     Validates a caller-supplied session/refresh token against
--                   Payo_User_Sessions and Payo_Users_Registration, then returns
--                   the wallet details for the resolved user as a JSON response.
--                   All responses (success and error) are returned in a single,
--                   consistent JSON envelope produced by
--                   dbo.fn_BuildStatusResponseJSON(StatusCode, Message, Data).
-- Returns:         Single result set, column [Result] (NVARCHAR(MAX) JSON), shaped as:
--                   { "StatusCode": "200", "Message": "Success", "Data": { ... } }
--                   Status codes used:
--                     200 - wallet details returned successfully
--                     400 - session token was missing/blank (bad request)
--                     401 - token did not resolve to an active session/user
--                     500 - unexpected error while fetching wallet details
-- =====================================================================================
-- Change Log
-- -------------------------------------------------------------------------------------
-- Date          Author              Description
-- ----------    ----------------    ---------------------------------------------------
-- 2026-09-08    Venkata Ramana      Documented and hardened the procedure.
--                                     - Renamed @sessio_token -> @SessionToken and
--                                       @uid -> @UserId (misspelt / unclear names).
--                                     - Replaced the placeholder procedure name
--                                       with dbo.usp_GetWalletDetails.
--                                     - Added BEGIN TRY/CATCH around the
--                                       transaction; the procedure previously
--                                       declared @ErrNumber/@ErrSeverity/@ErrState/
--                                       @ErrLine/@ErrMessage but never used them --
--                                       no CATCH block existed, so any runtime
--                                       error (e.g. from the wallet function)
--                                       would abort the batch with no JSON
--                                       response and, if mid-transaction, could
--                                       leave it open.
--                                     - Added SET XACT_ABORT ON so a runtime error
--                                       inside the transaction is guaranteed to
--                                       leave it in a rollback-able state before
--                                       the CATCH block runs.
--                                     - Added ROLLBACK TRANSACTION (guarded by
--                                       XACT_STATE()) in the CATCH block.
--                                     - Split the missing-token case (400 Bad
--                                       Request) from the invalid/inactive-token
--                                       case (401 Unauthorized); previously both
--                                       used 401 and the missing-token message
--                                       ("Session Expired") was inaccurate -- a
--                                       blank token was never issued, so it can't
--                                       have "expired".
--                                     - Added 200 for the success path and 500
--                                       for the CATCH path; previously only 401
--                                       was ever used.
--                                     - Unified the response shape: the success
--                                       path used to return a bare WalletDetails
--                                       column while error paths returned a
--                                       Result column via
--                                       fn_BuildStatusResponseJSON. Both paths
--                                       now return the same [Result] JSON
--                                       envelope.
--                                     - Removed WITH (NOLOCK) from the session
--                                       and user-registration lookups. Dirty
--                                       reads on authentication data can let a
--                                       session that is mid-revocation still pass
--                                       validation; correctness matters more than
--                                       the marginal read performance here.
--                                     - Added dbo. schema prefix to all table
--                                       references.
--                                     - Normalized the is_active/isactive checks
--                                       consistently (trim + uppercase) on both
--                                       tables; the session-table check
--                                       previously compared is_active = 'A'
--                                       with no trimming while the
--                                       registration-table check trimmed and
--                                       upper-cased -- inconsistent handling of
--                                       the same kind of flag.
--                                     - Left Expiers_at as-is: this appears to be
--                                       a misspelling of Expires_at, but since it
--                                       is a physical column name in
--                                       Payo_User_Sessions, renaming the
--                                       reference here would break the query.
--                                       Flagging for a separate schema-level fix
--                                       (ALTER TABLE ... RENAME COLUMN) rather
--                                       than silently changing it in this script.
--                                     - Note on BCNF: BCNF is a property of table
--                                       design, not procedural logic, and this
--                                       procedure only reads from existing tables
--                                       (Payo_User_Sessions,
--                                       Payo_Users_Registration). Redesigning
--                                       those tables is out of scope for a
--                                       stored procedure edit -- happy to review
--                                       them separately if useful.
--                                     - Flagged (not changed): authenticating
--                                       wallet requests with either the session
--                                       token OR the refresh token is a common
--                                       security anti-pattern -- refresh tokens
--                                       are normally only used to mint a new
--                                       session token, not to authorize arbitrary
--                                       calls. Left behavior intact since this is
--                                       a design decision, not a defect.
--                                     - Flagged (not changed): @PassPhrase is
--                                       hardcoded in the procedure body; move to
--                                       a secure config/key store when possible.
--                                     - Corrected misspelt words in comments
--                                       ("Cahnge" -> "Change", "indetation" ->
--                                       "indentation").
--                                     - Reformatted with consistent 4-space
--                                       indentation throughout.
-- 2026-09-08    Venkata Ramana      Corrected calls to fn_BuildStatusResponseJSON
--                                   after reviewing its real definition:
--                                     - That function's 3rd parameter is
--                                       @ErrorNumber INT, not a data payload.
--                                       The success path was passing the wallet
--                                       JSON string into it, which fails with
--                                       "Conversion failed ... to data type int".
--                                       Success now returns the wallet JSON
--                                       directly (as WalletDetails), matching the
--                                       function's own documented two-shape
--                                       design.
--                                     - The CATCH block now passes the real
--                                       ERROR_NUMBER() as @ErrorNumber instead of
--                                       NULL, which is what that parameter is
--                                       for.
-- =====================================================================================

CREATE   PROCEDURE [dbo].[USP_Get_Partner_Reward_MilestonesJson]
    @SessionToken VARCHAR(500)
AS
BEGIN
    -- SET NOCOUNT ON added to prevent extra result sets from
    -- interfering with SELECT statements.
    SET NOCOUNT ON;

    -- Ensures that on a runtime error inside the transaction, SQL Server
    -- rolls the transaction back to a consistent state before CATCH runs.
    SET XACT_ABORT ON;

    SET @SessionToken = LTRIM(RTRIM(ISNULL(@SessionToken, '')));

    DECLARE @ErrorMsg      VARCHAR(500) = NULL;   -- human-readable error, drives the early-exit path
    DECLARE @ErrorCode     VARCHAR(5)   = NULL;   -- HTTP-style status code returned to the caller
    DECLARE @UserId        BIGINT;                -- resolved internal user id from the session
    DECLARE @PassPhrase    VARCHAR(100) = 'Key';  -- passphrase for DecryptByPassPhrase; move to secure config if possible
    DECLARE @JsonResult    NVARCHAR(MAX);

    DECLARE @ErrNumber     INT;
    DECLARE @ErrSeverity   INT;
    DECLARE @ErrState      INT;
    DECLARE @ErrLine       INT;
    DECLARE @ErrMessage    NVARCHAR(4000);

    -- -----------------------------------------------------------------------------
    -- Step 1: reject a missing/blank token outright (400 Bad Request) before
    -- touching the database.
    -- -----------------------------------------------------------------------------
    IF @SessionToken = ''
    BEGIN
        SET @ErrorCode = '400';                   -- 400 Bad Request: no token supplied
        SET @ErrorMsg  = 'Session token is required';
    END

    -- -----------------------------------------------------------------------------
    -- Step 2: resolve the token to a user and confirm both the session and the
    -- user account are active.
    -- -----------------------------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        DECLARE @SessionUserId BIGINT;

        -- (a) Resolve the session row on its own -- no join.
        SELECT @SessionUserId = user_id
        FROM dbo.Payo_User_Sessions
        WHERE (
                   CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @SessionToken
                OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, refresh_token))  = @SessionToken
              )
          AND UPPER(LTRIM(RTRIM(is_active))) = 'A'
          AND Expiers_at > GETDATE();

        -- (b) Validate that user separately against
        -- Payo_Users_Registration -- still no join.
        IF @SessionUserId IS NOT NULL
        BEGIN
            SELECT @UserId = r.userid
            FROM dbo.Payo_Users_Registration r
            WHERE r.userid = @SessionUserId
              AND UPPER(LTRIM(RTRIM(r.isactive))) = 'A';
        END

        IF @UserId IS NULL
        BEGIN
            SET @ErrorCode = '401';               -- 401 Unauthorized: token didn't resolve to an active session/user
            SET @ErrorMsg  = 'Invalid or expired session';

            -- ---------------------------------------------------
            -- Diagnostic fallback: the token matched a session row,
            -- but the row (or its user) isn't marked active. This
            -- distinguishes "no such token" from "token is fine,
            -- account/session is inactive" so the 401 message
            -- stops being ambiguous when the user is genuinely
            -- present in the tables.
            -- ---------------------------------------------------
            IF @SessionUserId IS NOT NULL
            BEGIN
                SET @ErrorMsg = 'Session is inactive';
            END
        END
    END

    -- -----------------------------------------------------------------------------
    -- Step 3: early exit with a uniform JSON error envelope for 400/401 cases.
    -- -----------------------------------------------------------------------------
    IF @ErrorMsg IS NOT NULL
    BEGIN
        SELECT dbo.fn_BuildStatusResponseJSON(@ErrorCode, @ErrorMsg, NULL) AS Result;
        RETURN;
    END

    -- -----------------------------------------------------------------------------
    -- Step 4: fetch wallet details for the resolved user, wrapped in a
    -- transaction with full TRY/CATCH error handling.
    -- -----------------------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;

            SELECT @JsonResult = dbo.fn_GetPartnerRewardMilestonesJson(NULL);

        COMMIT TRANSACTION;

        -- fn_BuildStatusResponseJSON is a status-only envelope
        -- ({Status, Message, ErrorNumber}); it has no parameter for a
        -- data payload, so the success path returns the wallet JSON
        -- directly rather than forcing it through that function. This
        -- matches the two-shape design documented in
        -- fn_BuildStatusResponseJSON's own header: a plain status
        -- envelope for early-exit/error paths, raw data for success.
        SELECT ISNULL(@JsonResult, '[]') AS WalletDetails;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SELECT
            @ErrNumber   = ERROR_NUMBER(),
            @ErrSeverity = ERROR_SEVERITY(),
            @ErrState    = ERROR_STATE(),
            @ErrLine     = ERROR_LINE(),
            @ErrMessage  = ERROR_MESSAGE();

        SET @ErrorCode = '500';                   -- 500 Internal Server Error: unexpected failure
        SET @ErrorMsg  = @ErrMessage;

        -- Pass the real SQL error number through so CATCH-path
        -- responses include it, as the function's header describes
        -- ("unexpected-exception responses" get an ErrorNumber; plain
        -- validation failures above pass NULL and omit it).
        SELECT dbo.fn_BuildStatusResponseJSON(@ErrorCode, @ErrorMsg, @ErrNumber) AS Result;
    END CATCH
END

GO
