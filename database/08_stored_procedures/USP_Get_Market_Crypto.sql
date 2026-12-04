/****** Object:  StoredProcedure [dbo].[USP_Get_Market_Crypto]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO


-- =================================================================================
-- Procedure:   USP_Get_Market_Crypto
-- Change (2026-08-04): fixed a double-nesting bug in the single-symbol branch.
--
-- GetCryptoMarketJson returns its own envelope: {"success":,"totalRecords":,
-- "data":{...}}. The previous version of this procedure embedded THAT WHOLE
-- STRING as the outer response's "Data" field, so a client calling with
-- @symbol would get Result.Data.data.symbol (double-nested) instead of
-- Result.Data.symbol. Fixed by extracting just the "$.data" path out of
-- GetCryptoMarketJson's return value before assigning it to Data below.
--
-- The @symbol IS NULL (full-list) branch is UNCHANGED - GetCryptoMarketListJson
-- is a separate function with its own (unverified) return contract, so it isn't
-- touched here to avoid guessing at a shape I haven't seen.
-- =================================================================================
CREATE PROCEDURE [dbo].[USP_Get_Market_Crypto]
    @session_token VARCHAR(MAX),
    @symbol        VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @PassPhrase     VARCHAR(100) = 'Key';
    DECLARE @ErrorMsg       VARCHAR(500) = NULL;
    DECLARE @StatusCode     INT          = NULL;
    DECLARE @uid            BIGINT       = NULL;
    DECLARE @session_status VARCHAR(10)  = NULL;
    DECLARE @Json           NVARCHAR(MAX);
    DECLARE @DataJson       NVARCHAR(MAX);   -- NEW: holds the unwrapped payload that actually goes into "Data"

    -- STEP 1: Reject requests with no credentials at all.
    IF @session_token IS NULL OR LTRIM(RTRIM(@session_token)) = ''
    BEGIN
        SET @ErrorMsg   = 'Session expired';
        SET @StatusCode = 401;
    END;

    -- STEP 2: Resolve the session and cascade through validity checks.
    IF @ErrorMsg IS NULL
    BEGIN
        SELECT TOP (1)
            @uid            = user_id,
            @session_status = is_active
        FROM Payo_User_Sessions
        WHERE (
                CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @session_token
                OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, refresh_token)) = @session_token
              )
          AND is_active = 'A'
          AND Expiers_at > GETDATE();

        IF @uid IS NULL
        BEGIN
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;
        END
        ELSE IF @session_status <> 'A'
        BEGIN
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;
        END
        ELSE IF NOT EXISTS (
            SELECT 1
            FROM Payo_Users_Registration
            WHERE userid = @uid AND isactive = 'A'
        )
        BEGIN
            SET @ErrorMsg   = 'User not found';
            SET @StatusCode = 403;
        END;
    END;

    -- STEP 3: Short-circuit on any auth/authorization failure.
    IF @ErrorMsg IS NOT NULL
    BEGIN
        SELECT (
            SELECT
                @StatusCode AS Status,
                @ErrorMsg   AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

        RETURN;
    END;

    -- STEP 4: Fetch and return the market data payload.
    BEGIN TRY
        IF @symbol IS NULL
        BEGIN
            SET @Json     = dbo.GetCryptoMarketListJson(DEFAULT, DEFAULT, DEFAULT, DEFAULT);
            SET @DataJson = ISNULL(@Json, '[]');   -- unchanged fallback/shape for the list branch
        END
        ELSE
        BEGIN
            SET @Json = dbo.GetCryptoMarketJson(@symbol);

            -- Unwrap GetCryptoMarketJson's own "data" object rather than
            -- nesting its whole {"success":,"totalRecords":,"data":{...}}
            -- envelope under this procedure's "Data" key. JSON_QUERY still
            -- throws its usual parser error (caught below, with position-aware
            -- diagnostics) if @Json itself is malformed.
            SET @DataJson = ISNULL(JSON_QUERY(@Json, '$.data'), '{}');
        END;

        SELECT (
            SELECT
                200                AS Status,
                'Success'          AS Message,
                JSON_QUERY(@DataJson) AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        DECLARE @CatchErrorMsg NVARCHAR(4000) = ERROR_MESSAGE();

        DECLARE @ErrPosTag      NVARCHAR(20) = 'position ';
        DECLARE @ErrPosTagLen   INT          = 9;
        DECLARE @ErrPosStart    INT          = CHARINDEX(@ErrPosTag, @CatchErrorMsg);
        DECLARE @ErrPos         INT          = NULL;

        IF @ErrPosStart > 0
        BEGIN
            DECLARE @ErrPosRaw NVARCHAR(10) =
                SUBSTRING(@CatchErrorMsg, @ErrPosStart + @ErrPosTagLen, 10);

            DECLARE @FirstNonDigit INT = PATINDEX('%[^0-9]%', @ErrPosRaw + 'X');

            SET @ErrPos = TRY_CONVERT(INT, LEFT(@ErrPosRaw, @FirstNonDigit - 1));
        END;

        IF @ErrPos IS NOT NULL AND @Json IS NOT NULL
        BEGIN
            DECLARE @CtxStart  INT = CASE WHEN @ErrPos - 40 < 1 THEN 1 ELSE @ErrPos - 40 END;
            DECLARE @Context   NVARCHAR(120) = SUBSTRING(@Json, @CtxStart, 120);

            SET @CatchErrorMsg =
                @CatchErrorMsg
                + ' | Symbol: ' + ISNULL(@symbol, '<full list>')
                + ' | Context around position ' + CONVERT(NVARCHAR(10), @ErrPos) + ': '
                + @Context;
        END;

        SELECT (
            SELECT
                500             AS Status,
                @CatchErrorMsg  AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END CATCH;
END
GO
