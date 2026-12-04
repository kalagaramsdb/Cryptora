/****** Object:  StoredProcedure [dbo].[usp_MergeStagingToFinal]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[usp_MergeStagingToFinal]
AS
BEGIN
    SET NOCOUNT ON;

    MERGE Payo_Crypto_Market AS tgt
    USING (
        -- de-dup staging per (coin, currency) in case of overlapping pages / re-runs
        SELECT *
        FROM (
            SELECT *,
                   ROW_NUMBER() OVER (
                       PARTITION BY CoinGeckoId, VsCurrency
                       ORDER BY FetchedAtUtc DESC
                   ) AS rn
            FROM Payo_Crypto_Market_Staging
        ) x
        WHERE rn = 1
    ) AS src
    ON tgt.CoinGeckoId = src.CoinGeckoId
   AND tgt.VsCurrency  = src.VsCurrency
    WHEN MATCHED THEN
        UPDATE SET
            tgt.Symbol                     = src.Symbol,
            tgt.Name                       = src.Name,
            tgt.Image                      = src.Image,
            tgt.CurrentPrice               = src.CurrentPrice,
            tgt.MarketCap                  = src.MarketCap,
            tgt.MarketCapRank              = src.MarketCapRank,
            tgt.TotalVolume                = src.TotalVolume,
            tgt.High24h                    = src.High24h,
            tgt.Low24h                     = src.Low24h,
            tgt.PriceChange24h             = src.PriceChange24h,
            tgt.PriceChangePercent24h      = src.PriceChangePercent24h,
            tgt.MarketCapChange24h         = src.MarketCapChange24h,
            tgt.MarketCapChangePercent24h  = src.MarketCapChangePercent24h,
            tgt.CirculatingSupply          = src.CirculatingSupply,
            tgt.TotalSupply                = src.TotalSupply,
            tgt.MaxSupply                  = src.MaxSupply,
            tgt.Ath                        = src.Ath,
            tgt.AthChangePercent           = src.AthChangePercent,
            tgt.AthDate                    = src.AthDate,
            tgt.Atl                        = src.Atl,
            tgt.AtlChangePercent           = src.AtlChangePercent,
            tgt.AtlDate                    = src.AtlDate,
            tgt.SparklineJson              = src.SparklineJson,
            tgt.LastUpdatedCoinGecko       = src.LastUpdatedCoinGecko,
            tgt.BinanceSymbolPair          = src.BinanceSymbolPair,
            tgt.BinanceLastPrice           = src.BinanceLastPrice,
            tgt.BinancePriceChange24h      = src.BinancePriceChange24h,
            tgt.BinancePriceChangePct24h   = src.BinancePriceChangePct24h,
            tgt.BinanceHigh24h             = src.BinanceHigh24h,
            tgt.BinanceLow24h              = src.BinanceLow24h,
            tgt.BinanceVolume24h           = src.BinanceVolume24h,
            tgt.BinanceQuoteVolume24h      = src.BinanceQuoteVolume24h,
            tgt.BinanceBidPrice            = src.BinanceBidPrice,
            tgt.BinanceAskPrice            = src.BinanceAskPrice,
            tgt.BinanceTradeCount          = src.BinanceTradeCount,
            tgt.LastFetchedUtc             = SYSUTCDATETIME()
    WHEN NOT MATCHED BY TARGET THEN
        INSERT (CoinGeckoId, Symbol, Name, Image, VsCurrency, CurrentPrice, MarketCap, MarketCapRank,
                TotalVolume, High24h, Low24h, PriceChange24h, PriceChangePercent24h,
                MarketCapChange24h, MarketCapChangePercent24h, CirculatingSupply, TotalSupply, MaxSupply,
                Ath, AthChangePercent, AthDate, Atl, AtlChangePercent, AtlDate, SparklineJson,
                LastUpdatedCoinGecko, BinanceSymbolPair, BinanceLastPrice, BinancePriceChange24h,
                BinancePriceChangePct24h, BinanceHigh24h, BinanceLow24h, BinanceVolume24h,
                BinanceQuoteVolume24h, BinanceBidPrice, BinanceAskPrice, BinanceTradeCount, LastFetchedUtc)
        VALUES (src.CoinGeckoId, src.Symbol, src.Name, src.Image, src.VsCurrency, src.CurrentPrice,
                src.MarketCap, src.MarketCapRank, src.TotalVolume, src.High24h, src.Low24h,
                src.PriceChange24h, src.PriceChangePercent24h, src.MarketCapChange24h,
                src.MarketCapChangePercent24h, src.CirculatingSupply, src.TotalSupply, src.MaxSupply,
                src.Ath, src.AthChangePercent, src.AthDate, src.Atl, src.AtlChangePercent, src.AtlDate,
                src.SparklineJson, src.LastUpdatedCoinGecko, src.BinanceSymbolPair, src.BinanceLastPrice,
                src.BinancePriceChange24h, src.BinancePriceChangePct24h, src.BinanceHigh24h,
                src.BinanceLow24h, src.BinanceVolume24h, src.BinanceQuoteVolume24h, src.BinanceBidPrice,
                src.BinanceAskPrice, src.BinanceTradeCount, SYSUTCDATETIME());
END

GO
