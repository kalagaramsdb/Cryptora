/****** Object:  StoredProcedure [dbo].[USP_Admin_Referral_Details]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
/* ================================================================
   USP_Admin_Referral_Details
   ----------------------------------------------------------------
   Validates an admin session token, then returns the referral
   admin report (built by dbo.UFN_Get_Referral_Admin) as JSON.

   NOTE ON RENAME:
   The original object was named USP_Admin_Referal_Details
   (misspelled). ALTER PROCEDURE cannot rename an object - it can
   only replace the body of a procedure that already has the exact
   name in the ALTER statement. To rename safely in production:

       EXEC sp_rename 'dbo.USP_Admin_Referal_Details',
                       'USP_Admin_Referral_Details';

   Do this ONLY after updating every caller (app code, other
   procs, jobs) to the new name, then deploy this corrected body
   with CREATE OR ALTER. This script assumes the rename has
   already happened / is being deployed fresh.
   ================================================================ */

CREATE   PROCEDURE [dbo].[USP_Admin_Referral_Details]
    /* [SECURITY FIX] VARCHAR(MAX) accepts an unbounded input string,
       which is passed straight into DecryptByPassPhrase - an
       attacker (or buggy client) could send a huge payload to waste
       CPU/memory on every call (cheap DoS vector). Session tokens
       are fixed-format, so bound the parameter to a sane max. Adjust
       the length to match your actual encrypted-token size. */
    @admin_session VARCHAR(400)
AS
BEGIN
    SET NOCOUNT ON;
    -- [SECURITY / ROBUSTNESS] Guarantees that any error automatically
    -- aborts and rolls back the batch instead of leaving the session
    -- in an ambiguous state. Harmless here since the proc is
    -- read-only, but it's cheap defense-in-depth and matches best
    -- practice for any proc with a TRY/CATCH.
    SET XACT_ABORT ON;

    -- Treat empty/whitespace-only input the same as NULL.
    SET @admin_session = NULLIF(LTRIM(RTRIM(@admin_session)), '');

    /* ----------------------------------------------------------------
       [CRITICAL SECURITY ISSUE] Hard-coded passphrase
       ----------------------------------------------------------------
       DECLARE @PassPhrase VARCHAR(100) = 'Key' is a serious
       vulnerability, independent of anything else in this proc:

         1. Weak secret - 'Key' is a trivially guessable literal;
            it provides almost no real cryptographic strength no
            matter which algorithm DecryptByPassPhrase negotiates.
         2. Exposed secret - anyone who can read the procedure
            definition (sys.sql_modules, SSMS "Script as", a
            db_owner/sysadmin account, a backup file, or source
            control) can read the passphrase in plaintext. Encrypting
            the procedure with WITH ENCRYPTION is reversible with
            widely available tools and is NOT a real protection.
         3. No rotation story - because the passphrase is baked into
            compiled code, rotating it means every previously issued
            session token silently stops validating, with no
            controlled migration path.

       RECOMMENDED FIX (not applied here to avoid changing runtime
       behavior without your sign-off, but should be prioritized):
         - Move to certificate-protected SYMMETRIC KEY encryption:
               OPEN SYMMETRIC KEY SessionKey
                   DECRYPTION BY CERTIFICATE SessionCert;
           instead of a bare passphrase.
         - If a passphrase truly must be used, pull it at runtime
           from a secured secret store (Azure Key Vault via
           EXTENSION, or a locked-down, column-encrypted config
           table) - never a literal in T-SQL.
         - Rotate the secret periodically; invalidate/reissue active
           sessions on rotation instead of failing silently.
    ---------------------------------------------------------------- */
    DECLARE @PassPhrase VARCHAR(100) = 'Key'; -- TODO: replace before production hardening (see note above)

    -- ----------------------------------------------------------------
    -- Response state (single source of truth for the JSON envelope)
    -- ----------------------------------------------------------------
    DECLARE @uid         BIGINT;          -- Resolved admin id from the session token
    DECLARE @JsonResult  NVARCHAR(MAX);   -- Payload returned to the caller on success
    DECLARE @ErrNumber   INT;             -- CATCH diagnostics
    DECLARE @ErrMessage  NVARCHAR(4000);  -- CATCH diagnostics

    BEGIN TRY

        -- ----------------------------------------------------------------
        -- STEP 1: Session token presence check.
        -- HTTP 400 Bad Request
        --   [BUG FIX] Originally returned 401 here. A missing/blank
        --   credential is a malformed request (nothing to evaluate),
        --   which is 400. 401 is reserved for a credential that WAS
        --   supplied but is invalid/expired - that's STEP 2 below.
        --   Distinguishing the two matters to API consumers deciding
        --   whether to prompt "please log in" (401) vs "malformed
        --   request, fix your client" (400).
        -- ----------------------------------------------------------------
        IF @admin_session IS NULL
        BEGIN
            SELECT (
                SELECT
                    400                          AS Status,
                    'Session token is required'  AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        -- ----------------------------------------------------------------
        -- STEP 2: Resolve admin id from the encrypted session token.
        -- HTTP 401 Unauthorized - token supplied but does not match
        --   any active session (invalid, forged, tampered, or expired).
        --
        --   [BUG FIX #1] Filter on is_active = 'A' BEFORE decrypting,
        --   not after. The original WHERE clause decrypted and
        --   string-compared every row in Payo_Admin_Sessions
        --   (including long-inactive ones) before AND-ing in the
        --   is_active check. Reordering lets the engine skip the
        --   (relatively expensive) decrypt call for rows that are
        --   already disqualified, and prevents inactive/expired
        --   sessions from ever reaching the comparison.
        --
        --   [BUG FIX #2] Added TOP (1). admin_id is expected to be
        --   unique per active session, but if that invariant is ever
        --   violated (duplicate active session rows for the same
        --   admin), a bare `SELECT @uid = ...` over multiple rows
        --   silently assigns the LAST row processed with no defined
        --   order - a classic non-deterministic-assignment bug.
        --   TOP (1) makes the "at most one row wins" behavior explicit
        --   (pair with an ORDER BY on session creation time if you
        --   want a specific one to win when duplicates exist).
        -- ----------------------------------------------------------------
        SELECT TOP (1) @uid = admin_id
        FROM   Payo_Admin_Sessions WITH (NOLOCK)
        WHERE  is_active = 'A'
          AND  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_session;

        IF @uid IS NULL
        BEGIN
            SELECT (
                SELECT
                    401                AS Status,
                    'Session expired'  AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        -- ----------------------------------------------------------------
        -- STEP 3: Confirm the resolved admin is an active user.
        -- HTTP 403 Forbidden
        --   [BUG FIX] Originally returned 401 with message
        --   "User not found". By this point the caller HAS presented
        --   valid, active-session credentials (STEP 2 succeeded) - so
        --   this is not an authentication failure, it's an
        --   authorization failure (valid identity, but the account
        --   is deactivated/removed and not permitted to proceed).
        --   401 vs 403 is a common REST-semantics mistake; using 403
        --   here lets API consumers correctly show "access denied"
        --   instead of re-prompting for login, which would be wrong -
        --   re-authenticating won't fix a deactivated account.
        -- ----------------------------------------------------------------
        IF NOT EXISTS (
            SELECT 1
            FROM   Payo_Admins WITH (NOLOCK)
            WHERE  admin_id = @uid
              AND  isActive = 'A'
        )
        BEGIN
            SELECT (
                SELECT
                    403                                        AS Status,
                    'Admin account is inactive or not found'   AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        -- ----------------------------------------------------------------
        -- STEP 4: Build and return the referral admin report.
        -- HTTP 200 OK
        -- ----------------------------------------------------------------
        SET @JsonResult = dbo.UFN_Get_Referral_Admin();

        SELECT (
            SELECT
                200                      AS Status,
                'Success'                AS Message,
                JSON_QUERY(@JsonResult)  AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH

        SELECT
            @ErrNumber  = ERROR_NUMBER(),
            @ErrMessage = ERROR_MESSAGE();

        -- ----------------------------------------------------------------
        -- HTTP 500 Internal Server Error
        --   [SECURITY FIX] The original response returned the raw
        --   engine error message (@ErrMessage) straight to the caller.
        --   That can leak table/column names, constraint names, or
        --   even fragments of query text to anyone who can trigger an
        --   error - useful reconnaissance for an attacker. Return a
        --   generic message externally; log the real detail
        --   server-side instead (uncomment/adapt the INSERT below to
        --   an actual error-log table).
        -- ----------------------------------------------------------------
        -- INSERT INTO dbo.Payo_Error_Log (ProcName, ErrNumber, ErrMessage, ErrDateUtc)
        -- VALUES ('USP_Admin_Referral_Details', @ErrNumber, @ErrMessage, SYSUTCDATETIME());

        SELECT (
            SELECT
                500                                                        AS Status,
                'An unexpected error occurred. Please try again later.'    AS Message,
                @ErrNumber                                                 AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH
END
GO
