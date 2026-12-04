/****** Object:  UserDefinedFunction [dbo].[GetCryptoMarketJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE FUNCTION [dbo].[GetCryptoMarketJson]
(
    @Symbol NVARCHAR(50)   -- e.g. 'BTC'
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @json NVARCHAR(MAX);
    DECLARE @total INT;

    SELECT @total = COUNT(*) FROM Payo_Crypto_Market_Staging;

    SELECT @json = (
        SELECT TOP (1)
            s.Symbol                                               AS symbol,
            s.BinanceSymbolPair                                    AS fullSymbol,
            s.CurrentPrice                                         AS currentPrice,
            s.PriceChange24h                                       AS priceChange24h,
            s.PriceChangePercent24h                                AS priceChangePercent24h,
            s.TotalVolume                                          AS volume24h,
            s.BinanceQuoteVolume24h                                AS quoteVolume24h,
            s.High24h                                              AS high24h,
            s.Low24h                                               AS low24h,
            JSON_QUERY(dbo.GetCryptoTimeframesJson(s.Symbol))       AS timeframes,
            JSON_QUERY(dbo.GetCryptoOrderBookJson(s.Symbol))        AS orderBookDepth,
            DATEDIFF_BIG(MILLISECOND, '1970-01-01', s.FetchedAtUtc) AS lastUpdate
        FROM Payo_Crypto_Market_Staging s
        JOIN dbo.Payo_Crypto_CanonicalId c
            ON c.Symbol = s.Symbol
           AND c.CryptoId = s.crypto_id          -- NEW: pin to the correct coin, not just the ticker
        WHERE s.Symbol = @Symbol
          AND s.VsCurrency = 'usd'
        ORDER BY s.FetchedAtUtc DESC             -- deterministic pick among any remaining duplicates
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN N'{"success":' + IIF(@json IS NULL, 'false', 'true') +
           N',"totalRecords":' + CAST(@total AS NVARCHAR(20)) +
           N',"data":' + ISNULL(@json, 'null') + N'}';
END
GO
