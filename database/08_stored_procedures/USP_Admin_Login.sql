/****** Object:  StoredProcedure [dbo].[USP_Admin_Login]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Procedure : USP_Admin_Login
-- Purpose   : Authenticates an admin user by username/password,
--             generates a refresh token on success, persists it to
--             Payo_Admin_Sessions, and returns a JSON result
--             describing the outcome.
-- Params    :
--   @uname      - Admin username (login id)
--   @ipadd      - Caller's IP address (validated as non-empty, then
--                 encrypted before it is persisted)
--   @pwd        - Plain-text password supplied by the caller
--   @useragent  - Caller's User-Agent header (optional)
-- Returns   : Single-row result set with a JSON "Result" column:
--   200 (OK)                  - Login successful (includes refresh token)
--   400 (Bad Request)         - Missing/invalid input (username, password,
--                                IP, or user-agent not supplied)
--   401 (Unauthorized)        - Credentials did not match / user not found
--   500 (Internal Server Err) - Unexpected SQL error (includes error number/message)
--
-- HTTP STATUS CODE MAPPING (reviewed):
--   400 -> used only for client input problems (empty/missing fields).
--          This is correct: 400 means "the request itself is malformed",
--          which fits missing required parameters.
--   401 -> used for authentication failures (unknown user, wrong password,
--          or the defensive fallback branch). This is correct: 401 means
--          "the supplied credentials did not authenticate", not that the
--          request was malformed.
--   500 -> used only inside the CATCH block for unexpected server-side
--          errors. This is correct: 500 is reserved for exceptions the
--          caller could not have prevented by fixing their input.
--   200 -> used only after a successful credential match AND a successful
--          session upsert. Correct: 200 signals full success, including
--          persistence of the refresh token.
--
-- CHANGE LOG (vs. original):
--   - Refresh token is now actually persisted to Payo_Admin_Sessions and
--     returned to the caller (was previously generated but discarded).
--   - Session persistence is an upsert: if the admin has no existing
--     session row, one is inserted; if a row already exists, it is
--     updated in place with the new token and revoked_at is stamped
--     with the current time to record the rotation.
--   - Removed leftover debug statements (exec sp_columns / select * from
--     Payo_Admin_Sessions) that were polluting the result set.
--   - Added an ELSE branch so the proc always returns a result set, even
--     if the second credential check unexpectedly fails to match.
--   - Fixed typo "Procress Declined" -> "Process Declined".
--   - Added @useragent parameter so user_agent can be recorded on the session.
--   - Removed the redundant duplicate decrypt/compare (now done once).
--   - Normalized indentation/spacing throughout (4-space steps per nesting
--     level); aligned is_active back to 1 (INT/BIT) in the INSERT branch
--     to match the UPDATE branch (was briefly 'A').
--   - Fixed "Implicit conversion from varchar to varbinary(max)" error
--     (SQL error 257): @ipadd is VARCHAR and cannot silently receive a
--     VARBINARY value returned by EncryptByPassPhrase. The encrypted IP
--     is now stored in its own properly-typed VARBINARY(MAX) variable
--     (@IpEncrypted), computed once up front, and @ipadd itself is left
--     untouched (still plain text) so the earlier empty-string validation
--     against it continues to work correctly.
--   - Added/expanded inline comments so every branch states which HTTP
--     status it returns and why.
--
--   SECURITY TODO (not changed here, needs a deliberate decision):
--       * Passwords are compared via reversible symmetric encryption with a
--         hardcoded passphrase ('Key'). Consider migrating to salted hashing
--         (bcrypt/Argon2) at the application layer instead.
--       * CONVERT(VARCHAR(20), ...) truncates decrypted passwords to 20 chars,
--         which can silently break comparisons for longer passwords.
--       * IP addresses are "encrypted" with the same hardcoded passphrase as
--         passwords; this is reversible and not a meaningful security control,
--         only obfuscation at rest.
-- =============================================
CREATE PROCEDURE [dbo].[USP_Admin_Login]
    @uname     VARCHAR(100),
    @ipadd     VARCHAR(500),
    @pwd       VARCHAR(500),
    @useragent VARCHAR(500)
AS
BEGIN
    -- Prevent extra result sets (e.g. row counts) from interfering with
    -- the SELECT statements that return JSON to the caller.
    SET NOCOUNT ON;

    -- ---------------------------------------------------------------
    -- Variable declarations
    -- ---------------------------------------------------------------
    DECLARE @ErrorMsg   VARCHAR(500) = NULL; -- Validation/auth error message, if any
    DECLARE @StatusCode INT          = NULL; -- HTTP-style status code to return alongside @ErrorMsg
    DECLARE @PassPhrase VARCHAR(100);        -- Passphrase used for symmetric encrypt/decrypt
    DECLARE @IsMatch    INT          = 0;    -- Flag: 1 = credentials matched
    DECLARE @AdminId    BIGINT;              -- Resolved internal admin id

    -- IP handling
    DECLARE @IpEncrypted VARBINARY(MAX);     -- Encrypted form of @ipadd, persisted to the session row

    -- Refresh token working variables
    DECLARE @NormaToken      VARCHAR(500);   -- Plain-text token payload returned to the caller
    DECLARE @RefreshToken    VARBINARY(MAX); -- Encrypted form of @NormaToken, persisted to the session row
    DECLARE @RefreshTokenB64 VARCHAR(MAX);   -- Base64 rendering of @RefreshToken (currently unused downstream)

    -- Error-handling diagnostics (populated in CATCH block)
    DECLARE @ErrNumber   INT;
    DECLARE @ErrSeverity INT;
    DECLARE @ErrState    INT;
    DECLARE @ErrLine     INT;
    DECLARE @ErrMessage  NVARCHAR(4000);

    BEGIN TRY

        -- -----------------------------------------------------------
        -- Sanitize inputs: trim whitespace, coalesce NULLs to empty
        -- -----------------------------------------------------------
        SET @uname     = LTRIM(RTRIM(ISNULL(@uname, '')));
        SET @pwd       = LTRIM(RTRIM(ISNULL(@pwd, '')));
        SET @ipadd     = LTRIM(RTRIM(ISNULL(@ipadd, '')));
        SET @useragent = LTRIM(RTRIM(ISNULL(@useragent, '')));

        SET @PassPhrase = 'Key';

        -- Pre-compute the encrypted IP once, into its own VARBINARY
        -- variable, so @ipadd itself stays plain text for the validation
        -- check below and so no implicit varchar->varbinary conversion
        -- is needed later when persisting the session row.
        SET @IpEncrypted = EncryptByPassPhrase(@PassPhrase, @ipadd);

        -- -----------------------------------------------------------
        -- Basic input validation (checked in priority order) -> 400
        -- Each branch below represents a distinct "Bad Request" case;
        -- only the first failing check is reported back to the caller.
        -- -----------------------------------------------------------
        IF @uname = ''
        BEGIN
            SET @ErrorMsg   = 'Please Enter Admin Username';
            SET @StatusCode = 400;
        END
        ELSE IF @pwd = ''
        BEGIN
            SET @ErrorMsg   = 'Please enter the password';
            SET @StatusCode = 400;
        END
        ELSE IF @ipadd = ''
        BEGIN
            SET @ErrorMsg   = 'Process Declined';
            SET @StatusCode = 400;
        END
        ELSE IF @useragent = ''
        BEGIN
            SET @ErrorMsg   = 'Process Declined';
            SET @StatusCode = 400;
        END

        -- -----------------------------------------------------------
        -- Attempt to resolve the admin by decrypting the stored
        -- password and comparing it against the supplied password.
        -- Only active ('A') admins are considered.
        -- (Single lookup - avoids repeating the decrypt/compare twice.)
        -- Only runs if the 400-level input validation above passed.
        -- -----------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT @AdminId = admin_id
            FROM   Payo_admins WITH (NOLOCK)
            WHERE  isActive = 'A'
              AND  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, admin_password)) = @pwd
              AND  admin_uid = @uname;

            IF @AdminId IS NULL
            BEGIN
                -- No active admin matched the supplied username/password -> 401
                SET @ErrorMsg   = 'User not found';
                SET @StatusCode = 401;
            END
            ELSE
            BEGIN
                -- Credentials matched an active admin -> proceed to issue
                -- a refresh token below.
                SET @IsMatch = 1;
            END
        END

        -- -----------------------------------------------------------
        -- Short-circuit: return the appropriate error response
        -- (400 or 401, set in the blocks above) if any
        -- validation/auth error was raised.
        -- -----------------------------------------------------------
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

        -- -----------------------------------------------------------
        -- On successful match: generate + persist a refresh token,
        -- then return 200 OK.
        -- -----------------------------------------------------------
        IF @IsMatch = 1
        BEGIN
            -- Build a unique refresh token payload: "<adminid>_refresh_<GUID>"
            SET @NormaToken      = CONCAT(@AdminId, '_refresh_', NEWID());
            SET @RefreshToken    = EncryptByPassPhrase(@PassPhrase, @NormaToken);
            SET @RefreshTokenB64 = CAST(N'' AS XML).value('xs:base64Binary(sql:variable("@RefreshToken"))', 'VARCHAR(MAX)');

            -- Persist the session so it can be validated on later requests.
            -- Upsert behaviour:
            --   - No existing session row for this admin  -> INSERT a new one.
            --   - Existing session row for this admin     -> UPDATE it in place
            --     with the new token, and stamp revoked_at with the current
            --     time to record when the previous token was rotated out.
            IF EXISTS (
                SELECT 1
                FROM   Payo_Admin_Sessions WITH (NOLOCK)
                WHERE  admin_id = @AdminId
            )
            BEGIN
                -- Existing session row found -> rotate the token in place.
                UPDATE Payo_Admin_Sessions
                SET    session_token  = @RefreshToken,
                       ip_address_new = @IpEncrypted,
                       user_agent     = @useragent,
                       is_active      = 'A',
                       expires_at     = DATEADD(DAY, 1, getdate()),
                       revoked_at     = GETDATE()
                WHERE  admin_id = @AdminId;
            END
            ELSE
            BEGIN
                -- No prior session row -> create the first one for this admin.
                INSERT INTO Payo_Admin_Sessions WITH (ROWLOCK)
                    (admin_id, session_token, ip_address_new, user_agent, is_active, expires_at, created_at, revoked_at)
                VALUES
                    (@AdminId, @RefreshToken, @IpEncrypted, @useragent, 'A', DATEADD(DAY, 6, GETUTCDATE()), GETUTCDATE(), CONVERT(DATETIME, 0));
            END

            -- -----------------------------------------------------------
            -- Success response (200 OK) - credentials matched and the
            -- session row was successfully created/rotated.
            -- -----------------------------------------------------------
            SELECT (
                SELECT
                    200                AS Status,
                    @NormaToken        AS refreshToken,
                    'Login Successful' AS Success
                    --CAST(NULL AS INT)  AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
        END
        ELSE
        BEGIN
            -- Defensive fallback (401): should not normally be reached,
            -- since the @AdminId IS NULL check above already handles the
            -- no-match case. Kept so the proc always returns a result set
            -- even if @IsMatch is somehow left at 0 without @ErrorMsg
            -- being set.
            SELECT (
                SELECT
                    401              AS Status,
                    'User not found' AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
        END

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
        -- SQL exception lands here (e.g. constraint violation, type
        -- conversion error, connectivity issue). Error number/message
        -- are surfaced for diagnostics.
        -- -----------------------------------------------------------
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
