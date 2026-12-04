/****** Object:  UserDefinedFunction [dbo].[GetCryptoTimeframeJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE FUNCTION [dbo].[GetCryptoTimeframeJson]
(
    @Symbol    NVARCHAR(50),
    @Timeframe VARCHAR(5)
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @LookbackCandles INT = 200;  -- history depth; raise if you want MA99 to warm up further back

    DECLARE @CurrentPrice DECIMAL(18,8);
    DECLARE @FirstClose   DECIMAL(18,8);
    DECLARE @MaxHigh      DECIMAL(18,8);
    DECLARE @MinLow       DECIMAL(18,8);
    DECLARE @Change       FLOAT;
    DECLARE @Range        FLOAT;
    DECLARE @MA7Json      NVARCHAR(MAX);
    DECLARE @MA25Json     NVARCHAR(MAX);
    DECLARE @MA99Json     NVARCHAR(MAX);
    DECLARE @Result       NVARCHAR(MAX);

    -- Latest close = currentPrice.
    SELECT TOP (1) @CurrentPrice = ClosePrice
    FROM dbo.Payo_Crypto_Candles
    WHERE Symbol = @Symbol AND Timeframe = @Timeframe
    ORDER BY OpenTimeUtc DESC;

    -- First close / max high / min low across the lookback window, used for
    -- "change" and "range". Computed once and reused via variables rather than
    -- recomputing the same CTE per field.
    ;WITH Recent AS (
        SELECT TOP (@LookbackCandles)
            OpenTimeUtc, ClosePrice, HighPrice, LowPrice
        FROM dbo.Payo_Crypto_Candles
        WHERE Symbol = @Symbol AND Timeframe = @Timeframe
        ORDER BY OpenTimeUtc DESC
    ),
    Ranked AS (
        SELECT *, ROW_NUMBER() OVER (ORDER BY OpenTimeUtc ASC) AS rn
        FROM Recent
    )
    SELECT
        @FirstClose = MIN(CASE WHEN rn = 1 THEN ClosePrice END),
        @MaxHigh    = MAX(HighPrice),
        @MinLow     = MIN(LowPrice)
    FROM Ranked;

    SET @Change = CASE WHEN @FirstClose IS NULL OR @FirstClose = 0 THEN NULL
                        ELSE ((@CurrentPrice - @FirstClose) / @FirstClose) * 100 END;
    SET @Range  = CASE WHEN @MinLow IS NULL OR @MinLow = 0 THEN NULL
                        ELSE ((@MaxHigh - @MinLow) / @MinLow) * 100 END;

    -- Moving average arrays. Each is computed once via the same CTE, referenced
    -- three times in one statement (valid - a CTE can be reused within the
    -- single statement that follows its WITH clause).
    ;WITH Recent AS (
        SELECT TOP (@LookbackCandles)
            OpenTimeUtc, ClosePrice
        FROM dbo.Payo_Crypto_Candles
        WHERE Symbol = @Symbol AND Timeframe = @Timeframe
        ORDER BY OpenTimeUtc DESC
    ),
    WithMA AS (
        SELECT
            OpenTimeUtc,
            ROW_NUMBER() OVER (ORDER BY OpenTimeUtc ASC) AS rn,
            AVG(ClosePrice) OVER (ORDER BY OpenTimeUtc ASC
                                   ROWS BETWEEN 6  PRECEDING AND CURRENT ROW) AS MA7,
            AVG(ClosePrice) OVER (ORDER BY OpenTimeUtc ASC
                                   ROWS BETWEEN 24 PRECEDING AND CURRENT ROW) AS MA25,
            AVG(ClosePrice) OVER (ORDER BY OpenTimeUtc ASC
                                   ROWS BETWEEN 98 PRECEDING AND CURRENT ROW) AS MA99
        FROM Recent
    )
    SELECT
        @MA7Json = (
            SELECT DATEDIFF_BIG(MILLISECOND, '1970-01-01', OpenTimeUtc) AS [time], MA7  AS [value]
            FROM WithMA WHERE rn >= 7  ORDER BY OpenTimeUtc FOR JSON PATH
        ),
        @MA25Json = (
            SELECT DATEDIFF_BIG(MILLISECOND, '1970-01-01', OpenTimeUtc) AS [time], MA25 AS [value]
            FROM WithMA WHERE rn >= 25 ORDER BY OpenTimeUtc FOR JSON PATH
        ),
        @MA99Json = (
            SELECT DATEDIFF_BIG(MILLISECOND, '1970-01-01', OpenTimeUtc) AS [time], MA99 AS [value]
            FROM WithMA WHERE rn >= 99 ORDER BY OpenTimeUtc FOR JSON PATH
        );

    -- Final assembly via FOR JSON PATH. The dotted alias "movingAverages.MA7"
    -- tells FOR JSON PATH to nest it under a "movingAverages" object - no manual
    -- string concatenation of the outer shape needed.
    SELECT @Result = (
        SELECT
            @CurrentPrice                        AS currentPrice,
            @Change                               AS change,
            @Range                                AS range,
            JSON_QUERY(ISNULL(@MA7Json,  '[]'))   AS [movingAverages.MA7],
            JSON_QUERY(ISNULL(@MA25Json, '[]'))   AS [movingAverages.MA25],
            JSON_QUERY(ISNULL(@MA99Json, '[]'))   AS [movingAverages.MA99],
            @MaxHigh                              AS high,
            @MinLow                               AS low
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN ISNULL(@Result, '{}');
END
GO
