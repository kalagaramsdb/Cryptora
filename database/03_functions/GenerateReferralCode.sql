/****** Object:  UserDefinedFunction [dbo].[GenerateReferralCode]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================
-- Function : GenerateReferralCode
-- Purpose  : Generates a random alphanumeric referral code and
--            guarantees it is not already used in
--            Payo_Users_Registration before returning it.
-- Params   : @Seed   - a NEWID() value passed in by the caller to
--                       seed the randomness (NEWID() cannot be
--                       called from inside this function - SQL
--                       Server disallows side-effecting operators
--                       like NEWID()/RAND() in function bodies)
--            @Length - desired code length (default 8)
-- =============================================
CREATE FUNCTION [dbo].[GenerateReferralCode] (@Seed UNIQUEIDENTIFIER, @Length INT = 8)
RETURNS VARCHAR(20)
AS
BEGIN
    DECLARE @Chars VARCHAR(36) = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    DECLARE @Code VARCHAR(20);
    DECLARE @Checksum INT;
    DECLARE @i INT;
    DECLARE @Attempt INT = 0;
    DECLARE @CurrentLength INT = @Length;
    DECLARE @CodeExists BIT = 1;

    -- GETDATE() is allowed inside functions (non-deterministic but
    -- not side-effecting, unlike NEWID()/RAND()). Combining it with
    -- @Seed and @Attempt gives us enough variation per retry without
    -- needing to call NEWID() in here.
    DECLARE @TimePart INT = DATEPART(MILLISECOND, GETDATE()) + DATEPART(SECOND, GETDATE()) * 1000;

    WHILE @CodeExists = 1
    BEGIN
        SET @Code = '';

        -- Mix seed + attempt + time component so each retry produces
        -- a different value even though we can't call NEWID() here
        SET @Checksum = ABS(CHECKSUM(@Seed, @Attempt, @TimePart));
        SET @i = 0;

        WHILE @i < @CurrentLength
        BEGIN
            SET @Code = @Code + SUBSTRING(@Chars, (@Checksum % 36) + 1, 1);
            SET @Checksum = @Checksum / 7 + @i + @Attempt;
            SET @i = @i + 1;
        END

        IF NOT EXISTS (
            SELECT 1 FROM Payo_Users_Registration WITH (NOLOCK)
            WHERE referral_code = @Code
        )
            SET @CodeExists = 0;
        ELSE
        BEGIN
            SET @Attempt = @Attempt + 1;
            SET @TimePart = @TimePart + @Attempt;  -- keep shifting the time-derived seed too

            IF @Attempt % 20 = 0 AND @CurrentLength < 20
                SET @CurrentLength = @CurrentLength + 1;
        END
    END

    RETURN @Code;
END;
GO
