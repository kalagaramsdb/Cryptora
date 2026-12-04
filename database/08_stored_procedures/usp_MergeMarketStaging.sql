/****** Object:  StoredProcedure [dbo].[usp_MergeMarketStaging]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[usp_MergeMarketStaging]
AS
BEGIN
    SET NOCOUNT ON;

    MERGE Payo_Crypto_Market AS tgt
    USING Payo_Crypto_Market_Staging AS src
        ON tgt.CoinGeckoId = src.CoinGeckoId
    WHEN MATCHED THEN
        UPDATE SET
            Symbol = src.Symbol,
            Name = src.Name,
            Image = src.Image,
            VsCurrency = src.VsCurrency,
            CurrentPrice = src.CurrentPrice,
            MarketCap = src.MarketCap,
            MarketCapRank = src.MarketCapRank,
            TotalVolume = src.TotalVolume,
            High24h = src.High24h,
            Low24h = src.Low24h,
            PriceChange24h = src.PriceChange24h,
            PriceChangePercent24h = src.PriceChangePercent24h,
            MarketCapChange24h = src.MarketCapChange24h,
            MarketCapChangePercent24h = src.MarketCapChangePercent24h,
            CirculatingSupply = src.CirculatingSupply,
            TotalSupply = src.TotalSupply,
            MaxSupply = src.MaxSupply,
            Ath = src.Ath,
            AthChangePercent = src.AthChangePercent,
            AthDate = src.AthDate,
            Atl = src.Atl,
            AtlChangePercent = src.AtlChangePercent,
            AtlDate = src.AtlDate,
            SparklineJson = src.SparklineJson,
            LastUpdatedCoinGecko = src.LastUpdatedCoinGecko,
            BinanceSymbolPair = src.BinanceSymbolPair,
            BinanceLastPrice = src.BinanceLastPrice,
            BinancePriceChange24h = src.BinancePriceChange24h,
            BinancePriceChangePct24h = src.BinancePriceChangePct24h,
            BinanceHigh24h = src.BinanceHigh24h,
            BinanceLow24h = src.BinanceLow24h,
            BinanceVolume24h = src.BinanceVolume24h,
            BinanceQuoteVolume24h = src.BinanceQuoteVolume24h,
            BinanceBidPrice = src.BinanceBidPrice,
            BinanceAskPrice = src.BinanceAskPrice,
            BinanceTradeCount = src.BinanceTradeCount,
            LastFetchedUtc = src.FetchedAtUtc
    WHEN NOT MATCHED BY TARGET THEN
        INSERT (
            CoinGeckoId, Symbol, Name, Image, VsCurrency, CurrentPrice, MarketCap, MarketCapRank,
            TotalVolume, High24h, Low24h, PriceChange24h, PriceChangePercent24h,
            MarketCapChange24h, MarketCapChangePercent24h, CirculatingSupply, TotalSupply, MaxSupply,
            Ath, AthChangePercent, AthDate, Atl, AtlChangePercent, AtlDate,
            SparklineJson, LastUpdatedCoinGecko,
            BinanceSymbolPair, BinanceLastPrice, BinancePriceChange24h, BinancePriceChangePct24h,
            BinanceHigh24h, BinanceLow24h, BinanceVolume24h, BinanceQuoteVolume24h,
            BinanceBidPrice, BinanceAskPrice, BinanceTradeCount, LastFetchedUtc
        )
        VALUES (
            src.CoinGeckoId, src.Symbol, src.Name, src.Image, src.VsCurrency, src.CurrentPrice, src.MarketCap, src.MarketCapRank,
            src.TotalVolume, src.High24h, src.Low24h, src.PriceChange24h, src.PriceChangePercent24h,
            src.MarketCapChange24h, src.MarketCapChangePercent24h, src.CirculatingSupply, src.TotalSupply, src.MaxSupply,
            src.Ath, src.AthChangePercent, src.AthDate, src.Atl, src.AtlChangePercent, src.AtlDate,
            src.SparklineJson, src.LastUpdatedCoinGecko,
            src.BinanceSymbolPair, src.BinanceLastPrice, src.BinancePriceChange24h, src.BinancePriceChangePct24h,
            src.BinanceHigh24h, src.BinanceLow24h, src.BinanceVolume24h, src.BinanceQuoteVolume24h,
            src.BinanceBidPrice, src.BinanceAskPrice, src.BinanceTradeCount, src.FetchedAtUtc
        );

    -- Optional: remove coins that dropped out of the CoinGecko universe entirely
    -- DELETE FROM crypto.Market WHERE CoinGeckoId NOT IN (SELECT CoinGeckoId FROM crypto.MarketStaging);
END

GO
