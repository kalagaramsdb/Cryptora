/****** Object:  StoredProcedure [dbo].[USP_User_Registrations_Phase2]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Procedure: USP_User_Registrations_Phase2
-- Purpose  : Updates an existing user's registration
--            details after validating session, Name,
--            Email, Password and Referral Code
-- Notes    : @referedby is a referral_code (not a userid).
--            It is resolved to the referring user's userid
--            (@refid) before being stored.
--            @email is OPTIONAL. If blank, it is stored as 'N.A.'.
--            If provided, it must pass the same format validation as before.
-- Output   : JSON result (Status, Message)
-- =============================================
CREATE PROCEDURE [dbo].[USP_User_Registrations_Phase2]
    @uid         VARCHAR(10),
    @fname       VARCHAR(500),
    @email       VARCHAR(500) = NULL,
    --@pwd         VARCHAR(500),
    @referedby   VARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY

        ----------------------------------------------------------
        -- 1. Trim inputs to avoid whitespace-only values
        ----------------------------------------------------------
        SET @uid       = LTRIM(RTRIM(ISNULL(@uid, '')));
        SET @fname     = LTRIM(RTRIM(ISNULL(@fname, '')));
        SET @email     = LTRIM(RTRIM(ISNULL(@email, '')));
        --SET @pwd       = LTRIM(RTRIM(ISNULL(@pwd, '')));
        SET @referedby = LTRIM(RTRIM(ISNULL(@referedby, '')));

        DECLARE @ErrorMsg VARCHAR(500) = NULL;
        declare @PassPhrase varchar(100)
        DECLARE @refid    BIGINT = NULL;   -- resolved userid of the referrer
         -- TODO: replace with a passphrase pulled from a secure config/secret store, not hardcoded
        SET @PassPhrase = 'Key';

        ----------------------------------------------------------
        -- 2. Resolve referral code -> referring userid (if supplied)
        --    Must happen before the validation chain below since
        --    later checks depend on @refid.
        ----------------------------------------------------------
        IF @referedby <> ''
        BEGIN
            SELECT @refid = userid
            FROM Payo_Users_Registration WITH (NOLOCK)
            WHERE referral_code = @referedby
              AND isactive = 'A';
        END
        select @referedby
        ----------------------------------------------------------
        -- 2b. Email is optional. If not supplied, default to 'N.A.'
        --     This must happen BEFORE the validation chain (not as
        --     another ELSE IF inside it) — otherwise matching this
        --     branch would short-circuit the password/referral/
        --     user-exists checks that follow it.
        ----------------------------------------------------------
        IF @email = ''
            SET @email = 'N.A.';

        ----------------------------------------------------------
        -- 3. Run all validations in a single chain.
        --    First failing rule sets @ErrorMsg; rest are skipped.
        ----------------------------------------------------------
        IF @uid = ''
            SET @ErrorMsg = 'Session Expired';
        ELSE IF @fname = ''
            SET @ErrorMsg = 'Please enter the full name';
        ELSE IF @fname LIKE '%[0-9]%'
            SET @ErrorMsg = 'Name should not contain numbers';
        ELSE IF @fname LIKE '%[^a-zA-Z ]%'
            SET @ErrorMsg = 'Name should contain only alphabets';

        -- Email format is only validated when the caller actually
        -- supplied one (i.e. it wasn't defaulted to 'N.A.' above).
        ELSE IF @email <> 'N.A.'
                AND (
                    @email LIKE '%[ ]%'
                    OR @email NOT LIKE '_%@_%.__%'
                    OR @email LIKE '%@%@%'
                    OR @email LIKE '%..%'
                    OR @email LIKE '.%' OR @email LIKE '%.'
                    OR @email LIKE '%[^a-zA-Z0-9@._-]%'
                )
            SET @ErrorMsg = 'Please enter a valid Email address';

        --ELSE IF @pwd = ''
        --    SET @ErrorMsg = 'Please enter the password';
        --ELSE IF @pwd LIKE '%[ ]%'
        --    SET @ErrorMsg = 'Password should not contain spaces';
        --ELSE IF LEFT(@pwd, 1) NOT LIKE '[A-Z]' COLLATE Latin1_General_CS_AS
        --    SET @ErrorMsg = 'Password should start with a capital letter';
        --ELSE IF @pwd NOT LIKE '%[a-zA-Z]%'
        --    SET @ErrorMsg = 'Password must contain at least one letter';
        --ELSE IF @pwd NOT LIKE '%[0-9]%'
        --    SET @ErrorMsg = 'Password must contain at least one number';
        --ELSE IF @pwd NOT LIKE '%[^a-zA-Z0-9]%'
        --    SET @ErrorMsg = 'Password must contain at least one special character';

        -- Referral checks only apply when a code was actually supplied
        ELSE IF @referedby <> '' AND @referedby LIKE '%[^a-zA-Z0-9]%'
            SET @ErrorMsg = 'Referral code should be alphanumeric only';
        ELSE IF @referedby <> '' AND @refid IS NULL
            SET @ErrorMsg = 'Invalid referral code';
        ELSE IF @referedby <> '' AND @refid = @uid
            SET @ErrorMsg = 'You cannot refer yourself';

        ELSE IF NOT EXISTS (
                    SELECT 1 FROM Payo_Users_Registration WITH (NOLOCK)
                    WHERE userid = @uid and is_otp_verified_for_registration = 'Y'
                )
            SET @ErrorMsg = 'User not found';

        ----------------------------------------------------------
        -- 4. Single exit point for all validation failures
        ----------------------------------------------------------
        IF @ErrorMsg IS NOT NULL
        BEGIN
            SELECT (SELECT '400' AS Status, @ErrorMsg AS Message
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) AS Result;
            RETURN;
        END

        --select @ErrorMsg

        --declare @otp_vefiy varchar(10) = (select )

        ----------------------------------------------------------
        -- 5. Update user record
        --    referred_by_userid stores the RESOLVED userid (@refid),
        --    not the raw referral code. NULL @refid means no referrer.
        --    email_address stores encrypted @email, which is either
        --    the caller-supplied address or the literal 'N.A.'.
        ----------------------------------------------------------
        BEGIN TRANSACTION;

            UPDATE Payo_Users_Registration WITH (ROWLOCK)
            SET full_name          = @fname,
                email_address = EncryptByPassPhrase(@PassPhrase, @email),
                --user_password = EncryptByPassPhrase(@PassPhrase, @pwd),
                referred_by_userid = @refid,
                --isactive           = 'A',
                is_mobile_verified = 'Y',
                updated_on         = GETDATE()
            WHERE userid = @uid;

            --insert into Payo_User_Sessions with (ROWLOCK) Payo_User_Sessions

        COMMIT TRANSACTION;

        --select * from Payo_User_Sessions with (nolock)

        ----------------------------------------------------------
        -- 6. Success response in JSON
        ----------------------------------------------------------
        SELECT (
            SELECT
                '200'         AS Status,
                'Registration updated successfully' AS Message,
                @uid        AS UserId,
                @fname      AS FullName,
                @email      AS Email,
                @refid      AS ReferedByUserId
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH

        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        DECLARE @ErrorMessage NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrorNumber  INT = ERROR_NUMBER();

        SELECT (
            SELECT
                '400'            AS Status,
                'Error'        AS Message,
                @ErrorNumber   AS ErrorNumber,
                @ErrorMessage  AS ErrorDetail
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH
END
GO
