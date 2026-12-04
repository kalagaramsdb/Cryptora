/****** Object:  StoredProcedure [dbo].[USP_User_Resigtrations_Phase1]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================================================
-- Procedure : USP_User_Resigtrations_Phase1
--             (name kept as-is for compatibility; note the "Resigtrations"
--              typo predates this revision - renaming requires a
--              CREATE/DROP + caller updates, out of scope here)
--
-- Purpose   : Phase 1 of user registration - validates the mobile number,
--             creates a placeholder user record, generates an OTP for mobile
--             verification, and returns the OTP to the caller. Full profile
--             details are filled in during a later registration phase.
--
--             Also supports resending the OTP for an existing, not-yet-verified
--             registration (@action = 'RESEND_OTP'), subject to a cooldown
--             between resends and a cap on total OTPs issued per registration.
--
-- Params    : @mobile              - 10-digit mobile number (no country code)
--             @mobile_country_Code - calling code, e.g. '91' for India
--             @action              - 'REGISTER' (default) or 'RESEND_OTP'
--
-- Output    : A single JSON object on every code path (validation failure,
--             success, and unexpected error), always with the same normalized
--             keys so the caller can parse it the same way regardless of
--             outcome:
--               Status       - status code (see below), as string
--               Message      - human-readable status/error message
--               UserId       - populated when known, else null (always BIGINT
--                              typed so the caller gets a consistent JSON
--                              number type, never a quoted string)
--               OTP          - populated only on success, else null
--               ErrorNumber  - populated only on unexpected SQL errors, else null
--
-- Status codes:
--   200 - success (OTP sent / resent)
--   401 - validation failure, no existing user context
--   202 - validation failure, but an existing pending userid is known
--   404 - resend requested but no pending registration found
--   429 - resend rate-limited (cooldown not elapsed, or max attempts hit)
--   501 - unexpected SQL error (see ErrorNumber)
--
-- Known open risks (flagged, not silently changed - confirm before fixing):
--   - @PassPhrase is a hardcoded literal. Move to a secure config/secret
--     store before production use.
--   - The Section 1 duplicate-registration pre-check still reads with
--     WITH (NOLOCK) and is advisory only (fast-fail for the common case).
--     The check that actually prevents duplicate rows is the one in
--     Section 5 inside the transaction (see revision history). That check
--     is a full/near-full scan under UPDLOCK,HOLDLOCK because the
--     encrypted `mobile` column isn't indexed - fine at low/moderate
--     volume, but coarser-grained locking than an indexed row lock under
--     high concurrency. A deterministic hash column (e.g. HASHBYTES over
--     country_code + mobile) backed by a real unique index would let SQL
--     Server take a single-row lock instead; not applied here since it
--     requires a schema change and backfill.
--   - CALLER-FACING BEHAVIOR CHANGE (this revision): a mobile number that
--     started registration but never completed OTP/mobile verification
--     now returns 202 (not 200 with a fresh OTP) on a second REGISTER
--     call. Any client relying on repeated REGISTER calls to resend an
--     OTP must switch to @action = 'RESEND_OTP' using the userid returned
--     in the 202 response.
--
-- Revision history:
--   Two revisions ago - fixed a UserId type inconsistency (202 path
--   returned VARCHAR instead of BIGINT), replaced two bare scalar
--   subqueries that could throw "Subquery returned more than 1 value" with
--   deterministic TOP (1) ... ORDER BY created_on DESC lookups, fixed a
--   Msg 4145 "non-boolean expression" error from a bare scalar subquery
--   used as a condition, and clarified validation-chain indentation.
--
--   Previous revision:
--     1. RESEND_OTP was returning status 404 ("no pending registration
--        found") for ANY validation failure, including plain format errors
--        (empty mobile, missing country code) inherited from the shared
--        Section 0 checks. Format failures now correctly return 401;
--        404 is reserved for the actual "no pending registration" case.
--     2. The "mobile OTP verified, profile pending" EXISTS check omitted
--        isactive = 'N', while the paired lookup that sets @userid for
--        that same case required it. A row could satisfy the EXISTS but
--        fail the lookup, leaving @ErrorMsg set and @userid NULL, which
--        silently misrouted the caller to 401 instead of 202. Both checks
--        now use the same filter.
--     3. @mob_count was typed DECIMAL for a COUNT() result; changed to INT.
--     4. Fixed a typo in a user-facing message ("comepleted" -> "completed").
--     5. Removed a leftover comment block with no executable code.
--
--   Previous revision:
--     6. Closed a duplicate-registration race condition. The Section 1
--        duplicate check ran under WITH (NOLOCK) before any transaction
--        was open, so two concurrent REGISTER calls for the same mobile
--        number could both read "not registered yet" and both proceed to
--        INSERT. Added a second, authoritative check inside the Section 5
--        transaction using WITH (UPDLOCK, HOLDLOCK): the second concurrent
--        call now blocks on this read until the first transaction commits,
--        then correctly sees the row and takes the duplicate/reuse path
--        instead of racing past it.
--
--   This revision:
--     7. Mobile number is now enforced as a hard unique key for REGISTER.
--        Previously, a row that was started but never verified at all
--        (isactive='N', is_mobile_verified='N',
--        is_otp_verified_for_registration='N') matched none of Section 1's
--        three specific-state checks and fell through silently to Section
--        5, which reused the row and issued a fresh OTP - effectively
--        letting REGISTER be called repeatedly for the same mobile number.
--        Added a catch-all check in Section 1: ANY existing row for a
--        mobile/country pair now blocks REGISTER with 202 and the known
--        userid, regardless of state. Callers must use RESEND_OTP to
--        continue an unverified registration instead of calling REGISTER
--        again. Section 5's race-safe UPDLOCK/HOLDLOCK re-check was
--        updated to match (checks for any row, not just isactive='Y'),
--        and its "reuse incomplete row" branch was removed since REGISTER
--        is now insert-only - Section 1/3 blocks before Section 5 is ever
--        reached when a row already exists.
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_User_Resigtrations_Phase1]
    @mobile               VARCHAR(20),
    @mobile_country_Code  VARCHAR(10),
    @action               VARCHAR(20) = 'REGISTER'   -- 'REGISTER' or 'RESEND_OTP'
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY

        ------------------------------------------------------------------
        -- Declarations upfront
        ------------------------------------------------------------------
        DECLARE @ErrorMsg   VARCHAR(500) = NULL;
        DECLARE @userid     VARCHAR(150);   -- dual purpose: (a) synthetic
                                             -- username 'Payo_<mobile>' built
                                             -- in Section 4, and (b) the
                                             -- existing numeric userid pulled
                                             -- back out in Section 1 when a
                                             -- 202 (pending) response is
                                             -- needed. Only one of these is
                                             -- ever live on a given code path.
        DECLARE @cont_code  VARCHAR(50);
        DECLARE @OTP        VARCHAR(10);
        DECLARE @PassPhrase VARCHAR(100);
        DECLARE @uid        BIGINT;
        DECLARE @rfcode     VARCHAR(20);
        DECLARE @rfAttempts INT = 0;
        SET @PassPhrase = 'Key';
        -- TODO (security): pull this from a secure config/secret store,
        --       not a hardcoded literal. See "Known open risks" above.

        -- Resend controls (tune here without touching logic below)
        DECLARE @ResendCooldownSeconds INT = 30;   -- min gap between resends
        DECLARE @MaxOtpAttempts        INT = 5;    -- total OTPs (initial + resends) allowed per registration
        DECLARE @LastOtpAt             DATETIME;
        DECLARE @OtpCount              INT;
        DECLARE @WaitSeconds           INT;

        ------------------------------------------------------------------
        -- 0. Basic mobile / country code format checks
        --    (shared by both REGISTER and RESEND_OTP)
        ------------------------------------------------------------------
        IF LTRIM(RTRIM(@mobile)) = ''
            SET @ErrorMsg = 'Please Enter Mobile Number';
        ELSE IF NOT (LEN(@mobile) = 10 AND @mobile LIKE '[6789]%' AND @mobile NOT LIKE '%[^0-9]%')
            SET @ErrorMsg = 'Mobile Number not valid';
        ELSE IF LTRIM(RTRIM(@mobile_country_Code)) = ''
            SET @ErrorMsg = 'Provide mobile country code';

        ------------------------------------------------------------------
        -- BRANCH: RESEND_OTP
        ------------------------------------------------------------------
        IF @action = 'RESEND_OTP'
        BEGIN
            -- Format failures return 401, matching the REGISTER branch's
            -- semantics; 404 is reserved for the actual "no pending
            -- registration" case below.
            IF @ErrorMsg IS NOT NULL
            BEGIN
                SELECT
                    '401' AS Status,
                    @ErrorMsg AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(10)) AS OTP,
                    CAST(NULL AS INT) AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
                RETURN;
            END

            -- Find the most recent pending, not-yet-verified registration
            -- for this mobile number. TOP (1) ... ORDER BY created_on DESC
            -- picks the latest row deterministically if more than one
            -- incomplete registration exists for this mobile/country pair.
            SELECT TOP (1) @uid = userid
            FROM Payo_Users_Registration WITH (NOLOCK)
            WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
              AND mobile_country_code = @mobile_country_Code
              AND is_otp_verified_for_registration = 'N'
              AND isactive = 'N'
            ORDER BY created_on DESC;

            IF @uid IS NULL
            BEGIN
                SELECT
                    '404' AS Status,
                    'No pending registration found for this mobile number. Please register again.' AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(10)) AS OTP,
                    CAST(NULL AS INT) AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
                RETURN;
            END

            --------------------------------------------------------------
            -- Rate-limit checks: max attempts + cooldown
            --------------------------------------------------------------
            SELECT
                @OtpCount  = COUNT(*),
                @LastOtpAt = MAX(created_at)
            FROM Payo_Otp_verifications WITH (NOLOCK)
            WHERE user_id = @uid
              AND identifier = 'M'
              AND otp_type = 'R';

            IF @OtpCount >= @MaxOtpAttempts
            BEGIN
                SELECT
                    '429' AS Status,
                    'Maximum OTP attempts reached. Please try again later or contact support.' AS Message,
                    @uid AS UserId,
                    CAST(NULL AS VARCHAR(10)) AS OTP,
                    CAST(NULL AS INT) AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
                RETURN;
            END

            IF @LastOtpAt IS NOT NULL AND DATEDIFF(SECOND, @LastOtpAt, GETDATE()) < @ResendCooldownSeconds
            BEGIN
                SET @WaitSeconds = @ResendCooldownSeconds - DATEDIFF(SECOND, @LastOtpAt, GETDATE());
                SELECT
                    '429' AS Status,
                    CONCAT('Please wait ', @WaitSeconds, ' second(s) before requesting another OTP.') AS Message,
                    @uid AS UserId,
                    CAST(NULL AS VARCHAR(10)) AS OTP,
                    CAST(NULL AS INT) AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
                RETURN;
            END

            --------------------------------------------------------------
            -- Passed rate-limit checks - generate and store new OTP
            --------------------------------------------------------------
            SET @OTP = CAST(FLOOR(RAND(CHECKSUM(NEWID())) * 9000) + 1000 AS VARCHAR(4));

            BEGIN TRANSACTION;

                -- Invalidate any previous unused OTPs for this user/type
                UPDATE Payo_Otp_verifications WITH (ROWLOCK)
                SET is_used = 1
                WHERE user_id = @uid
                  AND identifier = 'M'
                  AND otp_type = 'R'
                  AND is_used = 0;

                INSERT INTO Payo_Otp_verifications WITH (ROWLOCK)
                    (user_id, identifier, otp_type, otp_hash, is_used, attempts, expires_at, created_at)
                VALUES
                    (@uid, 'M', 'R', EncryptByPassPhrase(@PassPhrase, @OTP), 0, 0, DATEADD(MINUTE, 10, GETDATE()), GETDATE());

            COMMIT TRANSACTION;

            SELECT
                '200' AS Status,
                'OTP Resent Successfully' AS Message,
                @uid AS UserId,
                @OTP AS OTP,
                CAST(NULL AS INT) AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
            RETURN;
        END

        ------------------------------------------------------------------
        -- BRANCH: REGISTER (default / original behavior)
        ------------------------------------------------------------------

        ------------------------------------------------------------------
        -- 1. Validation chain - the checks below are siblings, not nested:
        --    @mob_count sets a generic "already registered" message, and
        --    the two EXISTS checks that follow always run afterward and
        --    can refine @ErrorMsg/@userid with a more specific outcome.
        --
        --    NOTE: this whole section runs under WITH (NOLOCK) and before
        --    any transaction is open, so it is a fast, advisory check only.
        --    It can be raced by a concurrent call and is NOT what prevents
        --    duplicate rows - see the authoritative check added in
        --    Section 5 under UPDLOCK,HOLDLOCK for that.
        ------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            DECLARE @mob_count AS INT = 0;

            -- Parenthesized so the OR doesn't escape the mobile/country
            -- filter (AND binds tighter than OR in T-SQL).
            SELECT @mob_count = COUNT(mobile)
            FROM Payo_Users_Registration WITH (NOLOCK)
            WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
              AND mobile_country_code = @mobile_country_Code
              AND isactive = 'A';

            IF @mob_count >= 1
            BEGIN
                SET @ErrorMsg = 'Mobile Number already registered';
            END

            IF EXISTS (
                        SELECT 1 FROM Payo_Users_Registration WITH (NOLOCK)
                        WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
                          AND mobile_country_code = @mobile_country_Code
                          AND is_otp_verified_for_registration = 'Y'
                          AND is_mobile_verified = 'N'
                          AND isactive = 'N'
                      )
            BEGIN
                -- Mobile OTP was verified for a prior registration attempt,
                -- and that user is still pending Phase 2 completion.
                SET @ErrorMsg = 'Mobile Verification Completed';
                SET @userid = (
                    SELECT TOP (1) userid
                    FROM Payo_Users_Registration WITH (NOLOCK)
                    WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
                      AND mobile_country_code = @mobile_country_Code
                      AND is_otp_verified_for_registration = 'Y'
                      AND isactive = 'N' AND is_mobile_verified = 'N'
                    ORDER BY created_on DESC
                );
            END

            IF EXISTS (
                        SELECT 1 FROM Payo_Users_Registration WITH (NOLOCK)
                        WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
                          AND mobile_country_code = @mobile_country_Code
                          AND is_otp_verified_for_registration = 'Y'
                          AND is_mobile_verified = 'Y'
                          AND isactive = 'N'
                      )
            BEGIN
                SET @ErrorMsg = 'Profile is completed! TPIN Generation is pending';
                SET @userid = (
                    SELECT TOP (1) userid
                    FROM Payo_Users_Registration WITH (NOLOCK)
                    WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
                      AND mobile_country_code = @mobile_country_Code
                      AND is_otp_verified_for_registration = 'Y'
                      AND is_mobile_verified = 'Y'
                      AND isactive = 'N'
                    ORDER BY created_on DESC
                );
            END

            -- THIS REVISION - catch-all uniqueness check. The three checks
            -- above (isactive='Y', OTP-verified/profile-pending,
            -- OTP-verified/profile-complete) only cover specific known
            -- states. A row that was started but never verified at all
            -- (isactive='N', is_mobile_verified='N',
            -- is_otp_verified_for_registration='N') matched none of them
            -- and fell through silently to Section 5, which reissued an
            -- OTP as if it were a fresh registration. Mobile number is now
            -- a hard unique key: ANY existing row for this mobile/country,
            -- regardless of state, blocks REGISTER. The caller must use
            -- RESEND_OTP (with the userid returned here) to continue an
            -- unverified registration instead.
            IF @ErrorMsg IS NULL AND EXISTS (
                        SELECT 1 FROM Payo_Users_Registration WITH (NOLOCK)
                        WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
                          AND mobile_country_code = @mobile_country_Code
                      )
            BEGIN
                SET @ErrorMsg = 'Registration already initiated for this mobile number. Please use RESEND_OTP to receive a new OTP.';
                SET @userid = (
                    SELECT TOP (1) userid
                    FROM Payo_Users_Registration WITH (NOLOCK)
                    WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
                      AND mobile_country_code = @mobile_country_Code
                    ORDER BY created_on DESC
                );
            END
        END

        ------------------------------------------------------------------
        -- 2. Resolve country short code only if prior checks passed
        --    (kept in its own block since it needs a lookup result)
        ------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT @cont_code = country_short_code
            FROM Payo_Country_List WITH (NOLOCK)
            WHERE country_calling_code = @mobile_country_Code;

            IF @cont_code IS NULL
                SET @ErrorMsg = 'Invalid country code';
        END

        ------------------------------------------------------------------
        -- 3. Single exit point for all validation failures
        ------------------------------------------------------------------
        IF @ErrorMsg IS NOT NULL
        BEGIN
            IF @userid = '' OR @userid IS NULL
            BEGIN
                SELECT
                    '401' AS Status,
                    @ErrorMsg AS Message,
                    CAST(NULL AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(10)) AS OTP,
                    CAST(NULL AS INT) AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
                RETURN;
            END
            ELSE
            BEGIN
                -- @userid cast to BIGINT so UserId is numerically typed
                -- here too, matching every other status branch.
                SELECT
                    '202' AS Status,
                    @ErrorMsg AS Message,
                    CAST(@userid AS BIGINT) AS UserId,
                    CAST(NULL AS VARCHAR(10)) AS OTP,
                    CAST(NULL AS INT) AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
                RETURN;
            END
        END

        ------------------------------------------------------------------
        -- 4. Build synthetic user id, OTP, referral code
        ------------------------------------------------------------------
        SET @userid = 'Payo_' + @mobile;

        -- Generate a random 4-digit OTP (1000-9999)
        SET @OTP = CAST(FLOOR(RAND(CHECKSUM(NEWID())) * 9000) + 1000 AS VARCHAR(4));
        ------------------------------------------------------------------
        -- (6 digit OTP, kept for reference / future use)
        ------------------------------------------------------------------
        --CAST(FLOOR(RAND(CHECKSUM(NEWID())) * 900000) + 100000 AS VARCHAR(6))

        -- Generate a unique referral code. GenerateReferralCode() has its own
        -- internal uniqueness retry, but we double-check here as a safety net
        -- in case of races or drift between the function and this table.
        SET @rfcode = dbo.GenerateReferralCode(NEWID(), 8);
        WHILE EXISTS (SELECT 1 FROM Payo_Users_Registration WITH (NOLOCK) WHERE referral_code = @rfcode)
        BEGIN
            SET @rfcode = dbo.GenerateReferralCode(NEWID(), 8);
            SET @rfAttempts += 1;
            IF @rfAttempts > 20 BREAK; -- safety net, astronomically unlikely with 8-char codes
        END

        ------------------------------------------------------------------
        -- 5. Create user record + OTP record together (all-or-nothing)
        ------------------------------------------------------------------
        BEGIN TRANSACTION;

        ------------------------------------------------------------------
        -- 5a. THIS REVISION - authoritative, race-safe uniqueness check.
        --
        --     Mobile number is now a hard unique key (see Section 1's
        --     catch-all check): ANY existing row for this mobile/country,
        --     in any state, should block REGISTER. Section 1 enforces this
        --     for the common case, but it reads under WITH (NOLOCK) before
        --     this transaction opened, so it's advisory only - two
        --     concurrent REGISTER calls for a brand-new mobile number could
        --     both pass it and both fall through to here. Re-checking now,
        --     under WITH (UPDLOCK, HOLDLOCK) and inside the open
        --     transaction, closes that gap: a concurrent call hitting this
        --     same read blocks until this transaction commits, then sees
        --     the committed row and correctly returns 401 instead of
        --     racing past it and inserting a second row.
        --
        --     Since REGISTER is unique-key enforced, this branch is now
        --     insert-only - there is no "reuse an incomplete row" path
        --     here any more; resuming an incomplete registration goes
        --     through RESEND_OTP instead.
        --
        --     Cost: since the encrypted `mobile` column has no supporting
        --     index, this is a scan under a locking hint rather than an
        --     indexed row lock, so the lock scope is coarser than ideal
        --     under high concurrency. See "Known open risks" above for the
        --     indexed/deterministic-hash alternative.
        ------------------------------------------------------------------
        IF EXISTS (
                    SELECT 1 FROM Payo_Users_Registration WITH (UPDLOCK, HOLDLOCK)
                    WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
                      AND mobile_country_code = @mobile_country_Code
                  )
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT
                '401' AS Status,
                'Mobile Number already registered' AS Message,
                CAST(NULL AS BIGINT) AS UserId,
                CAST(NULL AS VARCHAR(10)) AS OTP,
                CAST(NULL AS INT) AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
            RETURN;
        END

        -- No existing row for this mobile - create a fresh placeholder
        -- registration row.
        INSERT INTO Payo_Users_Registration WITH (ROWLOCK)
            (username, email_address, mobile, mobile_country_code, user_password, full_name, country_id,
             referral_code, KYC_status_id, is_mobile_verified, isactive, issuspended, suspension_reason,
             last_login_ip, last_login_at, deleted_on, closure_reason, created_on, updated_on, is_otp_verified_for_registration)
        VALUES
            (EncryptByPassPhrase(@PassPhrase, @userid), EncryptByPassPhrase(@PassPhrase, 'N.A.'), EncryptByPassPhrase(@PassPhrase, @mobile), @mobile_country_Code, EncryptByPassPhrase(@PassPhrase, 'N.A.'), 'N.A.',
             @cont_code, @rfcode, 0, 'N',
             'N', 'N', 'N.A.', 'N.A.', CAST(0 AS DATETIME),
             CAST(0 AS DATETIME), 'N.A.', GETDATE(), GETDATE(), 'N');

        SET @uid = SCOPE_IDENTITY();

        -- OTP valid for 5 minutes, stored encrypted
        INSERT INTO Payo_Otp_verifications WITH (ROWLOCK)
            (user_id, identifier, otp_type, otp_hash, is_used, attempts, expires_at, created_at)
        VALUES
            (@uid, 'M', 'R', EncryptByPassPhrase(@PassPhrase, @OTP), 0, 0, DATEADD(MINUTE, 5, GETDATE()), GETDATE());

        COMMIT TRANSACTION;

        ------------------------------------------------------------------
        -- 6. Success response
        ------------------------------------------------------------------
        SELECT
            '200' AS Status,
            'OTP Sent Successfully' AS Message,
            @uid AS UserId,
            @OTP AS OTP,
            CAST(NULL AS INT) AS ErrorNumber
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;

    END TRY
    BEGIN CATCH

        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        DECLARE @ErrorMessage NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrorNumber  INT = ERROR_NUMBER();

        SELECT
            '501' AS Status,
            @ErrorMessage AS Message,
            CAST(NULL AS BIGINT) AS UserId,
            CAST(NULL AS VARCHAR(10)) AS OTP,
            @ErrorNumber AS ErrorNumber
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;

    END CATCH
END
GO
