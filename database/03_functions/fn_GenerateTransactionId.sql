/****** Object:  UserDefinedFunction [dbo].[fn_GenerateTransactionId]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Function:    fn_GenerateTransactionId
--
-- Purpose:     Generates a reference id of the form:
--                  <Prefix>_<yyMMddHHmmss (12 digits)><uid>  -- 15 numeric
--                                                                digits after
--                                                                the prefix
--              e.g. Deposit,     uid = 489 -> DEP_260723160245489
--                   Transaction, uid = 489 -> TXN_260723160245489
--                   Withdrawal,  uid = 489 -> WD_260723160245489
--
-- Parameters:  @Type VARCHAR(20) - one of:
--                  'DEPOSIT'     -> prefix 'DEP'
--                  'TRANSACTION' -> prefix 'TXN'
--                  'WITHDRAWAL'  -> prefix 'WD'
--              (case-insensitive; unrecognized values fall back to 'TXN'
--               -- see Notes, scalar functions can't THROW/RAISERROR).
--              @uid  BIGINT     - caller's resolved user id (e.g. from
--                                 USP_Get_Wallet_Details); always placed at
--                                 the end of the 15-digit numeric portion.
--
-- Numeric-portion behavior (unchanged from the prefix-less version):
--              1. Build <timestamp><uid>.
--              2. If exactly 15 digits, use as-is.
--              3. If fewer than 15 digits, append pseudo-random filler
--                 digits at the end (after uid) until it reaches 15.
--              4. If more than 15 digits (uid itself is long), keep the
--                 rightmost 15 digits, trimming from the FRONT of the
--                 timestamp first, so uid is preserved in full as long as
--                 uid itself is <= 15 digits.
--
-- Notes:       - T-SQL scalar functions cannot call THROW/RAISERROR, so an
--                unrecognized @Type does not error -- it silently falls
--                back to the 'TXN' prefix. Validate @Type at the call site
--                (e.g. a CHECK constraint or app-level enum) if you need a
--                hard failure on typos instead.
--              - Filler digits are pseudo-random (SYSDATETIME() + @@SPID
--                via CHECKSUM), not cryptographically random. NEWID()/
--                RAND()/CRYPT_GEN_RANDOM are disallowed inside scalar
--                functions in SQL Server ("invalid use of a side-effecting
--                operator"), so this is the workaround.
--              - Uniqueness is not guaranteed by this function alone for
--                the "fill" case (short uid). If you need a hard
--                guarantee, keep a UNIQUE constraint on the id column and
--                retry on violation at the insert call site.
-- =============================================================================
CREATE FUNCTION [dbo].[fn_GenerateTransactionId]
(
    @Type VARCHAR(20),
    @uid  BIGINT
)
RETURNS VARCHAR(20)
AS
BEGIN
    DECLARE @Prefix VARCHAR(5) =
        CASE UPPER(LTRIM(RTRIM(@Type)))
            WHEN 'DEPOSIT'     THEN 'DEP'
            WHEN 'TRANSACTION' THEN 'TXN'
            WHEN 'WITHDRAWAL'  THEN 'WD'
            WHEN 'BONUS'  THEN 'BNS'
            ELSE 'TXN'   -- fallback for unrecognized @Type; see Notes
        END;

    -- yyMMddHHmmss, 12 digits, e.g. 260723160245
    DECLARE @Timestamp VARCHAR(12) = FORMAT(GETDATE(), 'yyMMddHHmmss');

    DECLARE @UidStr    VARCHAR(20) = CONVERT(VARCHAR(20), @uid);
    DECLARE @Combined  VARCHAR(32) = @UidStr + @Timestamp;
    DECLARE @Len       INT = LEN(@Combined);
    DECLARE @NumericId VARCHAR(15);

    IF @Len = 15
    BEGIN
        SET @NumericId = @Combined;
    END
    ELSE IF @Len < 15
    BEGIN
        DECLARE @FillCount INT = 15 - @Len;

        -- Pseudo-random digits to fill the gap (see Notes above).
        DECLARE @Seed BIGINT = ABS(CHECKSUM(SYSDATETIME(), @@SPID));
        DECLARE @FillDigits VARCHAR(20) =
            RIGHT(REPLICATE('0', 20) + CONVERT(VARCHAR(20), @Seed), @FillCount);

        SET @NumericId = @Combined + LEFT(@FillDigits, @FillCount);
    END
    ELSE -- @Len > 15: keep the rightmost 15 digits so @uid stays intact
    BEGIN
        SET @NumericId = RIGHT(@Combined, 15);
    END

    RETURN @Prefix + '_' + @NumericId;
END
GO
