/****** Object:  StoredProcedure [dbo].[usp_UpsertCoinKlines]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- 2.2 Upsert Binance klines for one symbol/interval.
--     Binance returns each kline as an ARRAY: [openTime, open, high, low, close,
--     volume, closeTime, quoteVolume, trades, ...]
CREATE   PROCEDURE [dbo].[usp_UpsertCoinKlines]
    @Symbol   NVARCHAR(50),        -- e.g. 'BTC'
    @Interval VARCHAR(5),          -- '1m','15m','1h','4h','1d','1w'
    @Json     NVARCHAR(MAX)        -- raw Binance klines JSON array-of-arrays
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CoinId INT = (SELECT CoinId FROM dbo.Coins WHERE Symbol = UPPER(@Symbol));
    IF @CoinId IS NULL
    BEGIN
        RAISERROR('Unknown symbol %s. Load it via usp_UpsertCoinMarkets first.', 16, 1, @Symbol);
        RETURN;
    END

    ;WITH Parsed AS (
        SELECT
            k.[key] AS ArrayIdx,
            CAST(JSON_VALUE(k.value, '$[0]') AS BIGINT)        AS OpenTime,
            CAST(JSON_VALUE(k.value, '$[1]') AS DECIMAL(38,18)) AS OpenPrice,
            CAST(JSON_VALUE(k.value, '$[2]') AS DECIMAL(38,18)) AS HighPrice,
            CAST(JSON_VALUE(k.value, '$[3]') AS DECIMAL(38,18)) AS LowPrice,
            CAST(JSON_VALUE(k.value, '$[4]') AS DECIMAL(38,18)) AS ClosePrice,
            CAST(JSON_VALUE(k.value, '$[5]') AS DECIMAL(38,8))  AS Volume,
            CAST(JSON_VALUE(k.value, '$[6]') AS BIGINT)         AS CloseTime,
            CAST(JSON_VALUE(k.value, '$[7]') AS DECIMAL(38,8))  AS QuoteAssetVolume,
            CAST(JSON_VALUE(k.value, '$[8]') AS INT)            AS NumberOfTrades
        FROM OPENJSON(@Json) k
    )
    MERGE dbo.CoinKlines AS tgt
    USING (SELECT @CoinId AS CoinId, @Interval AS Interval, * FROM Parsed) AS src
        ON tgt.CoinId = src.CoinId AND tgt.Interval = src.Interval AND tgt.OpenTime = src.OpenTime
    WHEN MATCHED THEN
        UPDATE SET tgt.HighPrice = src.HighPrice, tgt.LowPrice = src.LowPrice,
                   tgt.ClosePrice = src.ClosePrice, tgt.Volume = src.Volume,
                   tgt.CloseTime = src.CloseTime, tgt.QuoteAssetVolume = src.QuoteAssetVolume,
                   tgt.NumberOfTrades = src.NumberOfTrades
    WHEN NOT MATCHED THEN
        INSERT (CoinId, Interval, OpenTime, OpenPrice, HighPrice, LowPrice, ClosePrice,
                Volume, CloseTime, QuoteAssetVolume, NumberOfTrades)
        VALUES (src.CoinId, src.Interval, src.OpenTime, src.OpenPrice, src.HighPrice, src.LowPrice,
                src.ClosePrice, src.Volume, src.CloseTime, src.QuoteAssetVolume, src.NumberOfTrades);
END
GO
