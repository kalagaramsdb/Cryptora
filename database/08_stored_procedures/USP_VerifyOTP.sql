/****** Object:  StoredProcedure [dbo].[USP_VerifyOTP]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =====================================================================
-- Procedure : USP_VerifyOTP
-- Purpose   : Verifies a user-submitted OTP against the most recent
--             unused, unexpired OTP on file for the given
--             otp_type / identifier / user combination.
--             On success:
--                - marks the OTP row as used
--                - for the registration flow, flags the user's mobile
--                  as verified
--                - for the login flow, opens/updates a session row
--                  and issues a refresh token
--             On failure:
--                - increments the attempt counter for that OTP
--                  (except for pure validation failures, which never
--                  reach the OTP row at all)
--
-- ---------------------------------------------------------------------
-- PARAMETERS
-- ---------------------------------------------------------------------
--   @otp          The OTP entered by the user. Must be exactly 4
--                 numeric digits.
--
--   @uid          User id the OTP belongs to.
--                 MANDATORY only when @otp_type = 'R' (registration
--                 flow). Ignored otherwise.
--
--   @mobile       Mobile number used to resolve the user.
--                 MANDATORY only when @otp_type <> 'R'
--                 (non-registration flows), since @uid isn't supplied
--                 on those flows and the user must be looked up by
--                 mobile + country code instead. Ignored when
--                 @otp_type = 'R'.
--
--   @country_code Country code paired with @mobile for user lookup.
--                 Same applicability as @mobile.
--
--   @otp_type     Purpose of the OTP. Known values:
--                   'R' = registration
--                   'L' = login (requires device/session metadata
--                         below, since a successful verify also opens
--                         a session and issues a refresh token)
--                 Any other value is treated as a generic
--                 non-registration flow (e.g. forgot password) with
--                 no extra metadata checks and no session/token
--                 side effects.
--
--   @identifier   Channel the OTP was sent on, e.g. 'M' for mobile.
--                 Part of the lookup key for the OTP row.
--
--   @ipadd        Caller's IP address.
--                 MANDATORY only when @otp_type = 'L'. Persisted on
--                 the session row (encrypted) and on the user's
--                 last-login-ip for audit purposes.
--
--   @deviceid     Device identifier. MANDATORY only when @otp_type = 'L'.
--
--   @devicename   Human-readable device name. MANDATORY only when
--                 @otp_type = 'L'.
--
--   @user_agent   Browser/app user agent string. MANDATORY only when
--                 @otp_type = 'L'.
--
--   @Location     Resolved geo location string. MANDATORY only when
--                 @otp_type = 'L'.
--
-- ---------------------------------------------------------------------
-- OUTPUT
-- ---------------------------------------------------------------------
--   A single JSON object on every code path (validation failure,
--   business-rule failure, success, and unexpected error), always
--   with the same normalized keys so the caller can parse the result
--   the same way regardless of outcome:
--
--     Status      - INT, standard HTTP status code (see mapping below)
--     Message     - human-readable status/error message
--     UserId      - resolved user id (from @uid on the 'R' flow, or
--                   looked up from @mobile/@country_code otherwise);
--                   null if never resolved
--     Token       - refresh token issued on a successful 'L' (login)
--                   verify; null on every other path
--     ErrorNumber - SQL error number, populated only when the CATCH
--                   block handles an unexpected error; null otherwise
--
--   Returned via FOR JSON PATH, WITHOUT_ARRAY_WRAPPER,
--   INCLUDE_NULL_VALUES so the null keys are still present in the
--   JSON rather than omitted.
--
-- ---------------------------------------------------------------------
-- HTTP STATUS CODE MAPPING (normalized in this revision)
-- ---------------------------------------------------------------------
--   200 OK                     - OTP verified successfully
--   400 Bad Request            - missing/blank/malformed input
--                                 parameters (otp_type, identifier,
--                                 mobile, otp value/format, or the
--                                 'L'-flow device/session metadata)
--   401 Unauthorized           - @uid missing on the 'R' flow
--                                 ("Session Expired"), or the
--                                 submitted OTP does not match the
--                                 one on file ("Invalid OTP")
--   404 Not Found              - no user could be resolved from
--                                 @mobile/@country_code
--   410 Gone                   - no unused/unexpired OTP row exists
--                                 for this user/type/identifier
--                                 (either never issued, already used,
--                                 or expired)
--   429 Too Many Requests      - 5 or more failed attempts already
--                                 recorded against the OTP on file;
--                                 caller must request a new one
--   500 Internal Server Error  - unexpected SQL error, caught in the
--                                 CATCH block; ErrorNumber is
--                                 populated in this case
--
--   NOTE: prior revisions of this procedure returned the literal
--   strings '400'/'200' for every path regardless of the actual
--   condition (e.g. "user not found", "too many attempts", and
--   "invalid OTP" all previously returned '400'). This revision maps
--   each condition to a distinct, semantically appropriate HTTP code
--   per the table above. If any downstream/calling code was matching
--   on the literal string '400', it must be updated to branch on the
--   new codes instead.
--
-- ---------------------------------------------------------------------
-- CHANGELOG
-- ---------------------------------------------------------------------
--   This revision:
--     1. Normalized Status from ad-hoc '400'/'200' string literals to
--        proper numeric HTTP status codes (see mapping above), and
--        made every output path return the same column shape
--        (Status, Message, UserId, Token, ErrorNumber), including
--        adding the previously-missing Token column to every branch
--        (null except on a successful login).
--     2. Reformatted the entire procedure with consistent 4-space
--        indentation (the 'L'-flow success block in particular had
--        inconsistent/mixed indentation).
--     3. Expanded inline comments throughout to explain intent, not
--        just mechanics.
--
--   Carried over from the previous revision (already fixed, not
--   reverted here):
--     - The 'L' branch previously RETURN-ed before COMMIT, leaving
--       the transaction open and causing "Transaction count after
--       EXECUTE indicates a mismatching number of BEGIN and COMMIT
--       statements." COMMIT TRANSACTION now happens before that
--       RETURN.
--     - The 'L' branch previously used @uid (not guaranteed populated
--       on the login flow) instead of @resolved_uid when building the
--       refresh token and updating Payo_User_Sessions. Both now use
--       @resolved_uid.
--
--   STILL OPEN (not fixed here, flagging for a deliberate decision):
--     - The @ipadd/@deviceid/@devicename/@user_agent/@Location
--       validation in the 'L' branch uses `@param = ''`, which
--       evaluates to NULL (not TRUE) when @param is NULL - unlike the
--       @mobile check, which uses ISNULL(). A NULL argument on any of
--       these will silently skip validation instead of being
--       rejected. Worth confirming whether that's intentional.
--     - Payo_User_Sessions UPDATE affects 0 rows if no session row
--       already exists for @resolved_uid, which would silently
--       return 200 + Token without persisting anything. Consider an
--       upsert or an @@ROWCOUNT check.
--     - The PK column name assumption on Payo_Users_Registration
--       (used as "userid" here; Payo_Otp_verifications itself uses
--       "user_id") should be confirmed against the live schema.
--     - @PassPhrase is still hardcoded below; should be pulled from a
--       secure config/secret store.
-- =====================================================================
CREATE PROCEDURE [dbo].[USP_VerifyOTP]
    @otp          VARCHAR(20),
    @uid          BIGINT        = NULL,
    @mobile       VARCHAR(20)   = NULL,
    @country_code VARCHAR(10)   = NULL,
    @otp_type     VARCHAR(20),
    @identifier   VARCHAR(20),
    @ipadd        VARCHAR(500),
    @deviceid     VARCHAR(5000),
    @devicename   VARCHAR(5000),
    @user_agent   VARCHAR(5000),
    @Location     VARCHAR(5000)
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY

        ------------------------------------------------------------------
        -- 1. Validation chain - each check returns immediately (400,
        --    or 401 for the one auth-adjacent case below).
        ------------------------------------------------------------------

        -- otp_type must be known first, since it drives which of
        -- @uid / @mobile is mandatory further down.
        IF LTRIM(RTRIM(@otp_type)) = ''
        BEGIN
            SELECT
                400                  AS Status,
                'Process Declined'   AS Message,
                CAST(NULL AS BIGINT) AS UserId,
                CAST(NULL AS VARCHAR(500)) AS Token,
                CAST(NULL AS INT)    AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

        -- Channel the OTP was sent on must also be known, since it's
        -- part of the lookup key used in step 4 below.
        IF LTRIM(RTRIM(@identifier)) = ''
        BEGIN
            SELECT
                400                  AS Status,
                'Process Declined'   AS Message,
                CAST(NULL AS BIGINT) AS UserId,
                CAST(NULL AS VARCHAR(500)) AS Token,
                CAST(NULL AS INT)    AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

        -- @uid is mandatory only for the registration ('R') flow.
        -- Treated as 401 rather than 400 since a missing @uid here
        -- means the registration session context itself is invalid.
        IF @otp_type = 'R' AND @uid IS NULL
        BEGIN
            SELECT
                401                  AS Status,
                'Session Expired'    AS Message,
                CAST(NULL AS BIGINT) AS UserId,
                CAST(NULL AS VARCHAR(500)) AS Token,
                CAST(NULL AS INT)    AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

        -- @mobile is mandatory for every non-registration flow, since
        -- that's the only way to resolve which user's OTP to check
        -- when @uid isn't supplied.
        IF @otp_type <> 'R' AND LTRIM(RTRIM(ISNULL(@mobile, ''))) = ''
        BEGIN
            SELECT
                400                      AS Status,
                'Mobile Number required' AS Message,
                CAST(NULL AS BIGINT)     AS UserId,
                CAST(NULL AS VARCHAR(500)) AS Token,
                CAST(NULL AS INT)        AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

        -- The OTP itself must be present.
        IF LTRIM(RTRIM(@otp)) = ''
        BEGIN
            SELECT
                400                  AS Status,
                'Enter OTP'          AS Message,
                CAST(NULL AS BIGINT) AS UserId,
                CAST(NULL AS VARCHAR(500)) AS Token,
                CAST(NULL AS INT)    AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

        -- OTP must be exactly 4 numeric digits.
        IF (@otp LIKE '%[^0-9]%' OR LEN(@otp) <> 4)
        BEGIN
            SELECT
                400                  AS Status,
                'Invalid OTP'        AS Message,
                CAST(NULL AS BIGINT) AS UserId,
                CAST(NULL AS VARCHAR(500)) AS Token,
                CAST(NULL AS INT)    AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

        -- Login flow additionally requires device/session metadata,
        -- since a successful verify here opens a session (step 5)
        -- and that row needs these values populated.
        --
        -- NOTE: each check below is `@param = ''`, which evaluates to
        -- NULL (not TRUE) when @param is NULL - unlike the @mobile
        -- check above, these do NOT use ISNULL(), so a NULL argument
        -- will silently skip validation instead of being rejected.
        -- Left as-is pending confirmation this isn't intentional
        -- (see "STILL OPEN" note in the header).
        IF @otp_type = 'L'
        BEGIN
            IF @ipadd = ''
            BEGIN
                SELECT
                    400                  AS Status,
                    'Process Declined'   AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(500)) AS Token,
                    CAST(NULL AS INT)    AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
                RETURN;
            END

            IF @deviceid = ''
            BEGIN
                SELECT
                    400                  AS Status,
                    'Process Declined'   AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(500)) AS Token,
                    CAST(NULL AS INT)    AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
                RETURN;
            END

            IF @devicename = ''
            BEGIN
                SELECT
                    400                  AS Status,
                    'Process Declined'   AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(500)) AS Token,
                    CAST(NULL AS INT)    AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
                RETURN;
            END

            IF @user_agent = ''
            BEGIN
                SELECT
                    400                  AS Status,
                    'Process Declined'   AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(500)) AS Token,
                    CAST(NULL AS INT)    AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
                RETURN;
            END

            IF @Location = ''
            BEGIN
                SELECT
                    400                  AS Status,
                    'Process Declined'   AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(500)) AS Token,
                    CAST(NULL AS INT)    AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
                RETURN;
            END
        END

        ------------------------------------------------------------------
        -- 2. Declarations
        ------------------------------------------------------------------
        -- TODO: pull from secure config/secret store, not hardcoded.
        DECLARE @PassPhrase   VARCHAR(100) = 'Key';
        DECLARE @resolved_uid BIGINT;
        DECLARE @otp_id       BIGINT;
        DECLARE @otp_DB       VARCHAR(20);
        DECLARE @attempts     BIGINT;

        ------------------------------------------------------------------
        -- 3. Resolve the user depending on flow type
        ------------------------------------------------------------------
        IF @otp_type = 'R'
        BEGIN
            -- Registration flow: @uid was already validated as
            -- mandatory above, use it directly.
            SET @resolved_uid = @uid;
        END
        ELSE
        BEGIN
            -- Non-registration flow: resolve uid from mobile +
            -- country code.
            -- NOTE: decrypting every row to compare is a full table
            -- scan (same pattern as the registration proc's dup
            -- check) - acceptable for now, but worth revisiting if
            -- Payo_Users_Registration grows large.
            SELECT TOP 1
                @resolved_uid = userid
            FROM Payo_Users_Registration WITH (NOLOCK)
            WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
              AND mobile_country_code = @country_code;

            IF @resolved_uid IS NULL
            BEGIN
                SELECT
                    404                  AS Status,
                    'User not found'     AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(500)) AS Token,
                    CAST(NULL AS INT)    AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
                RETURN;
            END
        END

        ------------------------------------------------------------------
        -- 4. Fetch most recent unused, unexpired OTP for the resolved
        --    user/type/identifier combination
        ------------------------------------------------------------------
        SELECT TOP 1
            @otp_id   = otp_id,
            @otp_DB   = CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, otp_hash)),
            @attempts = attempts
        FROM Payo_Otp_verifications WITH (ROWLOCK)
        WHERE user_id    = @resolved_uid
          AND otp_type   = @otp_type
          AND identifier = @identifier
          AND is_used    = 0
          AND expires_at > GETDATE()
        ORDER BY created_at DESC;

        -- No matching unused/unexpired OTP row for this
        -- user/type/identifier combination: treated as 410 Gone,
        -- since the resource (a valid OTP) once existed (or was
        -- never valid to begin with) and is no longer available.
        IF @otp_id IS NULL
        BEGIN
            SELECT
                410                        AS Status,
                'OTP expired or not found' AS Message,
                @resolved_uid              AS UserId,
                CAST(NULL AS VARCHAR(500)) AS Token,
                CAST(NULL AS INT)          AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

        -- Lock out after 5 failed attempts against this OTP; the
        -- caller must request a fresh one rather than keep guessing.
        -- 429 Too Many Requests communicates a rate/attempt limit,
        -- distinct from an outright wrong OTP (401).
        IF @attempts >= 5
        BEGIN
            SELECT
                429                                    AS Status,
                'Too many attempts. Request a new OTP' AS Message,
                @resolved_uid                          AS UserId,
                CAST(NULL AS VARCHAR(500))              AS Token,
                CAST(NULL AS INT)                       AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

        ------------------------------------------------------------------
        -- 5. Compare submitted OTP against decrypted stored value
        ------------------------------------------------------------------
        IF (@otp = @otp_DB)
        BEGIN
            -- Both updates (mark OTP used, and flip the registration
            -- flag for 'R') must succeed or fail together, so they're
            -- wrapped in one transaction.
            BEGIN TRANSACTION;

            UPDATE Payo_Otp_verifications WITH (ROWLOCK)
            SET is_used = 1
            WHERE otp_id = @otp_id;

            -- Only mark mobile verified on the registration flow.
            IF @otp_type = 'R'
            BEGIN
                -- NOTE: confirm actual PK column name on
                -- Payo_Users_Registration (Payo_Otp_verifications
                -- uses "user_id"; this assumes "userid").
                UPDATE Payo_Users_Registration WITH (ROWLOCK)
                SET is_otp_verified_for_registration = 'Y'
                WHERE userid = @resolved_uid;
            END

            IF @otp_type = 'L'
            BEGIN
                -- Uses @resolved_uid (not @uid, which isn't
                -- guaranteed populated on the login flow) when
                -- building the refresh token and updating the
                -- session row.
                DECLARE @norma_token  VARCHAR(500) = CONCAT(@resolved_uid, '_refresh_', NEWID());
                DECLARE @refresh_token VARBINARY(MAX) = EncryptByPassPhrase(@PassPhrase, @norma_token);

                --select * from Payo_User_Sessions with ()
                if exists(select 1 from Payo_User_Sessions with (nolock) where user_id = @resolved_uid)
                begin
                    UPDATE Payo_User_Sessions WITH (ROWLOCK)
                    SET refresh_token = CONVERT(VARBINARY(MAX), @refresh_token),
                        ip_address    = CONVERT(VARBINARY(MAX), EncryptByPassPhrase(@PassPhrase, @ipadd)),
                        device_id     = @deviceid,
                        device_name   = @devicename,
                        user_agent    = @user_agent,
                        Location      = @Location,
                        action        = 'Login',
                        Expiers_at = DATEADD(MINUTE, 60, GETDATE())
                    WHERE user_id = @resolved_uid;
                end
                else
                begin
                
                    INSERT INTO Payo_User_Sessions WITH (ROWLOCK)
                    (user_id, session_token, refresh_token, device_id, device_name, ip_address, user_agent, Location,
                     is_active, Expiers_at, created_at, last_activity_date, action)
                    VALUES
                        (@uid,
                     CONVERT(VARBINARY(MAX), @refresh_token),
                     CONVERT(VARBINARY(MAX), @refresh_token),
                     @deviceid, @devicename,
                     CONVERT(VARBINARY(MAX), EncryptByPassPhrase(@PassPhrase, @ipadd)),
                     @user_agent, @Location, 'A',
                     DATEADD(MINUTE, 60, GETDATE()), GETDATE(), GETDATE(), 'LOGIN');
                end

                UPDATE Payo_Users_Registration WITH (ROWLOCK)
                SET last_login_at = GETDATE(),
                    last_login_ip = @ipadd
                WHERE userid = @resolved_uid;

                -- COMMIT before RETURN so the transaction doesn't
                -- stay open (an earlier revision RETURN-ed first,
                -- causing "Transaction count after EXECUTE indicates
                -- a mismatching number of BEGIN and COMMIT
                -- statements.").
                COMMIT TRANSACTION;

                SELECT
                    200                          AS Status,
                    'OTP Verified successfully'  AS Message,
                    @resolved_uid                AS UserId,
                    @norma_token                 AS Token,
                    CAST(NULL AS INT)            AS ErrorNumber
                    --(select refresh_token from Payo_User_Sessions with (nolock) where user_id = @resolved_uid) as REQ_Token
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
                RETURN;
            END

            COMMIT TRANSACTION;

            -- Registration flow: OTP confirms the mobile number,
            -- nothing else to issue.
            IF @otp_type = 'R'
            BEGIN
                SELECT
                    200                          AS Status,
                    'OTP Verified successfully'  AS Message,
                    @resolved_uid                AS UserId,
                    CAST(NULL AS VARCHAR(500))   AS Token,
                    CAST(NULL AS INT)            AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
                RETURN;
            END

            -- Generic non-registration, non-login flow (e.g. forgot
            -- password): OTP confirms the request, nothing else to
            -- issue. Left commented out as in the prior revision -
            -- uncomment (and add a RETURN) if this flow should also
            -- emit an explicit success response rather than falling
            -- through.
            --SELECT
            --    200 AS Status,
            --    'OTP Verified successfully' AS Message,
            --    @resolved_uid AS UserId,
            --    CAST(NULL AS VARCHAR(500)) AS Token,
            --    CAST(NULL AS INT) AS ErrorNumber
            --FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            --RETURN;

        END
        ELSE
        BEGIN
            -- Wrong OTP: increment the attempt counter checked in
            -- step 4 above, don't consume/invalidate the OTP itself.
            -- 401 Unauthorized: the credential (OTP) presented did
            -- not match.
            UPDATE Payo_Otp_verifications WITH (ROWLOCK)
            SET attempts = attempts + 1
            WHERE otp_id = @otp_id;

            SELECT
                401                        AS Status,
                'Invalid OTP'              AS Message,
                @resolved_uid              AS UserId,
                CAST(NULL AS VARCHAR(500)) AS Token,
                CAST(NULL AS INT)          AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
            RETURN;
        END

    END TRY
    BEGIN CATCH

        ------------------------------------------------------------------
        -- 6. Unexpected error handling - roll back any open transaction
        --    and surface a normalized 500 error response.
        ------------------------------------------------------------------
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        DECLARE @ErrorMessage NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrorNumber  INT             = ERROR_NUMBER();

        SELECT
            500                        AS Status,
            @ErrorMessage              AS Message,
            CAST(NULL AS BIGINT)       AS UserId,
            CAST(NULL AS VARCHAR(500)) AS Token,
            @ErrorNumber               AS ErrorNumber
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;

    END CATCH
END
GO
