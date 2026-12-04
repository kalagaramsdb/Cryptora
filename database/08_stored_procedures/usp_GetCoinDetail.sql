/****** Object:  StoredProcedure [dbo].[usp_GetCoinDetail]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- 3.2 Single-symbol detail — matches your requested envelope exactly,
--     including MA7/MA25/MA99 per timeframe and current order book depth.
CREATE   PROCEDURE [dbo].[usp_GetCoinDetail]
    @Symbol NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CoinId INT = (SELECT CoinId FROM dbo.Coins WHERE Symbol = UPPER(@Symbol));
    IF @CoinId IS NULL
    BEGIN
        SELECT CAST('{"success":false,"message":"Symbol not found"}' AS NVARCHAR(MAX)) AS Result;
        RETURN;
    END

    DECLARE @FullSymbol NVARCHAR(50) = (SELECT ISNULL(FullSymbol, Symbol + 'USDT') FROM dbo.Coins WHERE CoinId = @CoinId);

    -- Latest snapshot (top-level current price / 24h stats)
    SELECT TOP (1) *
    INTO #Latest
    FROM dbo.CoinMarketSnapshot
    WHERE CoinId = @CoinId
    ORDER BY CapturedAt DESC;

    -- Moving averages per interval (last 99 candles, most recent last)
    ;WITH RankedKlines AS (
        SELECT *,
               ROW_NUMBER() OVER (PARTITION BY Interval ORDER BY OpenTime DESC) AS rn
        FROM dbo.CoinKlines
        WHERE CoinId = @CoinId
    ),
    WithMA AS (
        SELECT Interval, OpenTime, ClosePrice, rn,
               AVG(CASE WHEN rn <= 7  THEN ClosePrice END) OVER (PARTITION BY Interval) AS MA7,
               AVG(CASE WHEN rn <= 25 THEN ClosePrice END) OVER (PARTITION BY Interval) AS MA25,
               AVG(CASE WHEN rn <= 99 THEN ClosePrice END) OVER (PARTITION BY Interval) AS MA99
        FROM RankedKlines
    )
    SELECT DISTINCT Interval, MA7, MA25, MA99
    INTO #MA
    FROM WithMA;

    -- Order book (latest snapshot)
    SELECT Side, Price, Quantity
    INTO #Book
    FROM dbo.OrderBookSnapshot
    WHERE CoinId = @CoinId;

    DECLARE @BestBid DECIMAL(38,18) = (SELECT MAX(Price) FROM #Book WHERE Side = 'BID');
    DECLARE @BestAsk DECIMAL(38,18) = (SELECT MIN(Price) FROM #Book WHERE Side = 'ASK');

    -- Assemble the nested JSON (built as a string via JSON_QUERY to preserve structure)
    DECLARE @TimeframesJson NVARCHAR(MAX) =
    (
        SELECT
            m.Interval AS [key_placeholder],  -- not used directly; see note below
            JSON_QUERY((
                SELECT MA7, MA25, MA99
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            )) AS movingAverages
        FROM #MA m
        FOR JSON PATH
    );

    SELECT
        1 AS success,
        (SELECT COUNT(*) FROM dbo.CoinMarketSnapshot) AS totalRecords,
        UPPER(@Symbol)                       AS [data.symbol],
        @FullSymbol                          AS [data.fullSymbol],
        l.Price                              AS [data.currentPrice],
        l.PriceChange24h                     AS [data.priceChange24h],
        l.PriceChangePercentage24h           AS [data.priceChangePercent24h],
        l.Volume24h                          AS [data.volume24h],
        l.High24h                            AS [data.high24h],
        l.Low24h                             AS [data.low24h],
        JSON_QUERY((
            SELECT Interval AS [key], MA7, MA25, MA99
            FROM #MA
            FOR JSON PATH
        ))                                    AS [data.timeframesRaw],
        JSON_QUERY((
            SELECT
                (SELECT Price, Quantity FROM #Book WHERE Side='BID' ORDER BY Price DESC FOR JSON PATH) AS bids,
                (SELECT Price, Quantity FROM #Book WHERE Side='ASK' ORDER BY Price ASC  FOR JSON PATH) AS asks,
                CASE WHEN @BestBid IS NOT NULL AND @BestAsk IS NOT NULL THEN @BestAsk - @BestBid END AS spread,
                CASE WHEN @BestBid IS NOT NULL AND @BestAsk IS NOT NULL THEN (@BestAsk + @BestBid) / 2 END AS midPrice
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ))                                    AS [data.orderBookDepth],
        l.LastUpdateEpochMs                  AS [data.lastUpdate]
    FROM #Latest l
    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;

    DROP TABLE #Latest;
    DROP TABLE #MA;
    DROP TABLE #Book;
END
GO
