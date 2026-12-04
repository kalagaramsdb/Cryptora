/****** Object:  UserDefinedFunction [dbo].[GetCryptoMarketJsonList]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

/* ---------------- Example usage ---------------- */
-- SELECT dbo.GetCryptoMarketJson('BTC') AS response;

/* ---------------- Table-valued alternative --------------
   If you'd rather call this for multiple symbols at once
   (e.g. a watchlist), use this inline TVF instead:
------------------------------------------------------------ */

CREATE   FUNCTION [dbo].[GetCryptoMarketJsonList]
(
    @Symbols NVARCHAR(MAX)   -- comma-separated, e.g. 'BTC,ETH,SOL'
)
RETURNS TABLE
AS
RETURN
(
    SELECT
        s.Symbol,
        (
            SELECT
                s.Symbol                       AS symbol,
                s.BinanceSymbolPair            AS fullSymbol,
                s.Name                         AS name,
                s.Image                        AS image,
                CAST(NULL AS NVARCHAR(MAX))    AS description,
                s.CurrentPrice                 AS currentPrice,
                s.PriceChange24h               AS priceChange,
                s.PriceChangePercent24h        AS priceChangePercent,
                s.High24h                      AS high24h,
                s.Low24h                       AS low24h,
                s.TotalVolume                  AS volume24h,
                s.MarketCap                    AS marketCap,
                s.MarketCapRank                AS rank,
                s.CirculatingSupply            AS circulatingSupply,
                s.TotalSupply                  AS totalSupply,
                s.MaxSupply                    AS maxSupply,
                s.Ath                          AS ath,
                s.Atl                          AS atl,
                JSON_QUERY(s.SparklineJson)    AS sparkline,
                s.LastUpdatedCoinGecko         AS lastUpdated
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS ResponseJson
    FROM Payo_Crypto_Market_Staging s
    INNER JOIN STRING_SPLIT(@Symbols, ',') sp ON LTRIM(RTRIM(sp.value)) = s.Symbol
);

-- SELECT * FROM dbo.GetCryptoMarketJsonList('BTC,ETH');

GO
