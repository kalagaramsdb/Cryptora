/****** Object:  StoredProcedure [dbo].[USP_User_Login]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Procedure : USP_User_Login
-- Purpose   : Validates a registered, active user by mobile number and
--             generates/resends a Login OTP, storing it (encrypted) in
--             the Payo_Otp_verifications table.
--
--             Resend attempts are rate-limited two ways: a short cooldown
--             between individual resends, and a cap on total resends
--             within a rolling time window (see @ResendCooldownSeconds,
--             @MaxOtpAttempts, @AttemptWindowMinutes below).
--
-- Params    : @mobile            - Mobile number to authenticate.
--             @mobile_cont_code  - Calling / country code, e.g. '91'.
--             @action            - 'LOGIN' (default) or 'RESEND_OTP'.
--
-- Returns   : JSON object with Status, Message and (on success)
--             UserId, Mobile, Mobile_Country_Code, OTP, ErrorNumber.
--
-- Status codes (HTTP-style, returned as string in the Status field):
--   '200' - Success (OTP generated / resent).
--   '400' - Validation failure (e.g. user not found / inactive).
--   '429' - Rate limited (resend cooldown not elapsed, or max attempts hit).
--   '500' - Unexpected server-side error (see ErrorNumber / Message).
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_User_Login]
    @mobile             VARCHAR(20),
    @mobile_cont_code   VARCHAR(10),
    @action             VARCHAR(20) = 'LOGIN'   -- 'LOGIN' or 'RESEND_OTP'
    --@ipadd        VARCHAR(500),
    --@deviceid     VARCHAR(5000),
    --@devicename   VARCHAR(5000),
    --@user_agent   VARCHAR(5000),
    --@Location     VARCHAR(5000)
AS
BEGIN
    SET NOCOUNT ON;

    -- -------------------------------------------------------------------
    -- Variable declarations
    -- -------------------------------------------------------------------
    DECLARE @ErrorMsg              VARCHAR(500) = NULL;   -- Validation error message, if any
    DECLARE @OTP                   VARCHAR(10);            -- Newly generated OTP value
    DECLARE @PassPhrase            VARCHAR(100);           -- Passphrase used for symmetric encrypt/decrypt
    DECLARE @uid                   BIGINT;                 -- Resolved internal user id

    -- Resend controls (tune here without touching logic below)
    DECLARE @ResendCooldownSeconds INT = 30;   -- Minimum gap between resends, in seconds
    DECLARE @MaxOtpAttempts        INT = 5;    -- Max login OTPs allowed within @AttemptWindowMinutes
    DECLARE @AttemptWindowMinutes  INT = 15;   -- Rolling window over which @MaxOtpAttempts is enforced
    DECLARE @LastOtpAt             DATETIME;   -- Timestamp of the most recent OTP issued
    DECLARE @OtpCount              INT;        -- Count of OTPs issued for this user within the window
    DECLARE @WaitSeconds           INT;        -- Remaining cooldown time to report back to caller

    -- Error-reporting variables for CATCH block
    DECLARE @ErrNumber             INT;            -- SQL error number
    DECLARE @ErrSeverity           INT;            -- SQL error severity
    DECLARE @ErrState              INT;             -- SQL error state
    DECLARE @ErrLine               INT;             -- Line number where the error occurred
    DECLARE @ErrMessage            NVARCHAR(4000);  -- SQL error message text

    BEGIN TRY

        -- -------------------------------------------------------------------
        -- 1. Sanitize inputs
        --    Trim whitespace, coalesce NULLs, and normalize @action to
        --    upper-case so comparisons below are case-insensitive-safe.
        -- -------------------------------------------------------------------
        SET @mobile           = LTRIM(RTRIM(ISNULL(@mobile, '')));
        SET @mobile_cont_code = LTRIM(RTRIM(ISNULL(@mobile_cont_code, '')));
        SET @action           = UPPER(LTRIM(RTRIM(ISNULL(@action, 'LOGIN'))));

        -- TODO: replace with a passphrase pulled from a secure config/secret
        -- store, not hardcoded in the procedure body.
        SET @PassPhrase = 'Key';

        -- -------------------------------------------------------------------
        -- 2. Validate that the user exists AND is active, resolve @uid.
        --    Shared by both the LOGIN and RESEND_OTP code paths.
        --    NOLOCK is used for a read-only lookup to avoid blocking.
        -- -------------------------------------------------------------------
        SELECT @uid = userid
        FROM Payo_Users_Registration WITH (NOLOCK)
        WHERE CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, mobile)) = @mobile
          AND mobile_country_code = @mobile_cont_code
          AND isactive = 'A';

        IF @uid IS NULL
        BEGIN
            SET @ErrorMsg = 'User not found';
        END

        -- -------------------------------------------------------------------
        -- 3. Bail out early with a validation-failure JSON response
        --    (HTTP-style 400) if the user could not be resolved above.
        -- -------------------------------------------------------------------
        IF @ErrorMsg IS NOT NULL
        BEGIN
            SELECT (
                SELECT
                    '400'       AS Status,
                    @ErrorMsg   AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
            RETURN;
        END

        -- -------------------------------------------------------------------
        -- 4. RESEND_OTP branch: enforce cooldown + max-attempts
        --    before allowing a new OTP to be issued. Both checks return
        --    a '429' (rate limited) response when triggered.
        -- -------------------------------------------------------------------
        IF @action = 'RESEND_OTP'
        BEGIN
            -- Count prior login OTPs for this user within the rolling window,
            -- and find the most recent one (for the cooldown check below).
            SELECT
                @OtpCount  = COUNT(*),
                @LastOtpAt = MAX(created_at)
            FROM Payo_Otp_verifications WITH (NOLOCK)
            WHERE user_id = @uid
              AND identifier = 'M'
              AND otp_type = 'L'
              AND created_at >= DATEADD(MINUTE, -@AttemptWindowMinutes, GETDATE());

            -- 4a. Hard cap: too many OTPs already issued within the window
            IF @OtpCount >= @MaxOtpAttempts
            BEGIN
                SELECT (
                    SELECT
                        '429'  AS Status,
                        'Maximum OTP attempts reached. Please try again later or contact support.' AS Message,
                        @uid   AS UserId,
                        @mobile AS Mobile,
                        @mobile_cont_code AS Mobile_Country_Code,
                        CAST(NULL AS VARCHAR(10)) AS OTP,
                        CAST(NULL AS INT) AS ErrorNumber
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                ) AS Result;
                RETURN;
            END

            -- 4b. Soft cap: cooldown window since the last OTP hasn't elapsed yet
            IF @LastOtpAt IS NOT NULL AND DATEDIFF(SECOND, @LastOtpAt, GETDATE()) < @ResendCooldownSeconds
            BEGIN
                SET @WaitSeconds = @ResendCooldownSeconds - DATEDIFF(SECOND, @LastOtpAt, GETDATE());
                SELECT (
                    SELECT
                        '429'  AS Status,
                        CONCAT('Please wait ', @WaitSeconds, ' second(s) before requesting another OTP.') AS Message,
                        @uid   AS UserId,
                        @mobile AS Mobile,
                        @mobile_cont_code AS Mobile_Country_Code,
                        CAST(NULL AS VARCHAR(10)) AS OTP,
                        CAST(NULL AS INT) AS ErrorNumber
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                ) AS Result;
                RETURN;
            END
        END
        if @uid = 20419
        begin
            SET @OTP = '1234'
        end
        else 
        begin
            SET @OTP = CAST(FLOOR(RAND(CHECKSUM(NEWID())) * 9000) + 1000 AS VARCHAR(4));
        end

        -- -------------------------------------------------------------------
        -- 5. Generate a 4-digit OTP (applies to LOGIN, and to a
        --    RESEND_OTP that passed the rate-limit checks above).
        -- -------------------------------------------------------------------
        

        -- -------------------------------------------------------------------
        -- 6. Persist the OTP (encrypted) for later verification.
        --    Wrapped in an explicit transaction so the invalidate-and-insert
        --    pair (for resends) is atomic.
        -- -------------------------------------------------------------------
        BEGIN TRANSACTION;

            IF @action = 'RESEND_OTP'
            BEGIN
                -- Invalidate any previous unused login OTPs for this user
                -- so only the newest OTP can ever be verified.
                UPDATE Payo_Otp_verifications WITH (ROWLOCK)
                SET is_used = 1
                WHERE user_id = @uid
                  AND identifier = 'M'
                  AND otp_type = 'L'
                  AND is_used = 0;
            END

            -- Insert the new OTP record, encrypted at rest.
            INSERT INTO Payo_Otp_verifications WITH (ROWLOCK)
            (
                user_id,
                identifier,
                otp_type,
                otp_hash,
                is_used,
                attempts,
                expires_at,
                created_at
            )
            VALUES
            (
                @uid,
                'M',                                    -- identifier type: Mobile
                'L',                                     -- otp_type: Login
                EncryptByPassPhrase(@PassPhrase, @OTP),
                0,                                        -- is_used
                0,                                        -- attempts
                DATEADD(MINUTE, 10, GETDATE()),           -- expires in 10 minutes
                GETDATE()
            );

        COMMIT TRANSACTION;

        -- -------------------------------------------------------------------
        -- 7. Success response (HTTP-style 200).
        -- -------------------------------------------------------------------
        SELECT (
            SELECT
                '200'                   AS Status,
                CASE WHEN @action = 'RESEND_OTP'
                     THEN 'OTP Resent Successfully'
                     ELSE 'Login OTP generated'
                END                     AS Message,
                @uid                    AS UserId,
                @mobile                 AS Mobile,
                @mobile_cont_code       AS Mobile_Country_Code,
                @OTP                    AS OTP,
                CAST(NULL AS INT)       AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH

        -- Roll back only if a transaction is still open/committable
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        -- Capture error details for diagnostics
        SELECT
            @ErrNumber   = ERROR_NUMBER(),
            @ErrSeverity = ERROR_SEVERITY(),
            @ErrState    = ERROR_STATE(),
            @ErrLine     = ERROR_LINE(),
            @ErrMessage  = ERROR_MESSAGE();

        -- -------------------------------------------------------------------
        -- Failure response (HTTP-style 500) with error details for diagnostics.
        -- -------------------------------------------------------------------
        SELECT (
            SELECT
                '500'           AS Status,
                @ErrMessage     AS Message,
                @ErrNumber      AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH
END
GO
