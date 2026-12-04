/****** Object:  StoredProcedure [dbo].[USP_Registration_Final]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE PROCEDURE   [dbo].[USP_Registration_Final]
	-- Add the parameters for the stored procedure here
	@uid varchar(100),
	@names varchar(500),
	@email varchar(500),
	@referalcode varchar(100)
AS
BEGIN
	-- SET NOCOUNT ON added to prevent extra result sets from
	-- interfering with SELECT statements.
	SET NOCOUNT ON;
	----------------------------------------------------------
        -- 1. Trim inputs to avoid whitespace-only values
        ----------------------------------------------------------
        SET @uid       = LTRIM(RTRIM(ISNULL(@uid, '')));
        SET @names     = LTRIM(RTRIM(ISNULL(@names, '')));
        SET @email     = LTRIM(RTRIM(ISNULL(@email, '')));
        --SET @pwd       = LTRIM(RTRIM(ISNULL(@pwd, '')));
        SET @referalcode = LTRIM(RTRIM(ISNULL(@referalcode, '')));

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
        IF @referalcode <> ''
        BEGIN
            SELECT @refid = userid
            FROM Payo_Users_Registration WITH (NOLOCK)
            WHERE referral_code = @referalcode
              AND isactive = 'A';
        END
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
        ELSE IF @names = ''
            SET @ErrorMsg = 'Please enter the full name';
        ELSE IF @names LIKE '%[0-9]%'
            SET @ErrorMsg = 'Name should not contain numbers';
        ELSE IF @names LIKE '%[^a-zA-Z ]%'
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
        ELSE IF @referalcode <> '' AND @referalcode LIKE '%[^a-zA-Z0-9]%'
            SET @ErrorMsg = 'Referral code should be alphanumeric only';
        ELSE IF @referalcode <> '' AND @refid IS NULL
            --begin
            --select @refid as refid
            SET @ErrorMsg = 'Invalid referral code';
            --end
        ELSE IF @referalcode <> '' AND @refid = @uid
            SET @ErrorMsg = 'You cannot refer yourself';

        ELSE IF NOT EXISTS (
                    SELECT 1 FROM Payo_Users_Registration WITH (NOLOCK)
                    WHERE userid = @uid and is_otp_verified_for_registration = 'Y'
                )
            SET @ErrorMsg = 'User not found';
        SELECT 
            @uid         AS UserId,
            @names       AS FullName,
            @email       AS Email,
            @referalcode AS ReferralCode,
            @ErrorMsg as Error
   
END
GO
