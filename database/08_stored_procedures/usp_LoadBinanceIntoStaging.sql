/****** Object:  StoredProcedure [dbo].[usp_LoadBinanceIntoStaging]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[usp_LoadBinanceIntoStaging]
    @QuoteSuffix NVARCHAR(10) = 'USDT'
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Url  NVARCHAR(4000) = N'https://api.binance.com/api/v3/ticker/24hr';
    DECLARE @Json NVARCHAR(MAX);
    DECLARE @Success BIT;

    EXEC dbo.usp_HttpGet @Url = @Url, @ResponseText = @Json OUTPUT, @Success = @Success OUTPUT;

    IF @Success = 0
    BEGIN
        RAISERROR('usp_LoadBinanceIntoStaging: Binance API call failed. Aborting Binance match step.', 16, 1);
        RETURN;
    END

    ;WITH Binance AS (
        SELECT *
        FROM OPENJSON(@Json)
        WITH (
            symbol             NVARCHAR(20)   '$.symbol',
            priceChange        FLOAT          '$.priceChange',
            priceChangePercent DECIMAL(18,6)  '$.priceChangePercent',
            lastPrice          FLOAT          '$.lastPrice',
            bidPrice           FLOAT          '$.bidPrice',
            askPrice           FLOAT          '$.askPrice',
            highPrice          FLOAT          '$.highPrice',
            lowPrice           FLOAT          '$.lowPrice',
            volume             DECIMAL(38,8)  '$.volume',
            quoteVolume        DECIMAL(38,8)  '$.quoteVolume',
            count              BIGINT         '$.count'
        )
    ),
    -- FIX: when multiple staging coins share the same Symbol (e.g. two
    -- unrelated projects both ticker "DAI" or "SAFE"), only the coin with
    -- the best (lowest) MarketCapRank is treated as the Binance-listed one.
    -- Nulls in MarketCapRank sort last. This prevents both duplicates from
    -- silently getting the same Binance price/volume data stamped on them.
    RankedStaging AS (
        SELECT
            s.CoinGeckoId,
            s.Symbol,
            ROW_NUMBER() OVER (
                PARTITION BY s.Symbol
                ORDER BY CASE WHEN s.MarketCapRank IS NULL THEN 1 ELSE 0 END, s.MarketCapRank
            ) AS rn
        FROM Payo_Crypto_Market_Staging s
        WHERE s.VsCurrency = 'usd'
    )
    UPDATE s
    SET s.BinanceSymbolPair        = b.symbol,
        s.BinanceLastPrice         = TRY_CAST(b.lastPrice AS DECIMAL(38,18)),
        s.BinancePriceChange24h    = TRY_CAST(b.priceChange AS DECIMAL(38,18)),
        s.BinancePriceChangePct24h = b.priceChangePercent,
        s.BinanceHigh24h           = TRY_CAST(b.highPrice AS DECIMAL(38,18)),
        s.BinanceLow24h            = TRY_CAST(b.lowPrice AS DECIMAL(38,18)),
        s.BinanceVolume24h         = b.volume,
        s.BinanceQuoteVolume24h    = b.quoteVolume,
        s.BinanceBidPrice          = TRY_CAST(b.bidPrice AS DECIMAL(38,18)),
        s.BinanceAskPrice          = TRY_CAST(b.askPrice AS DECIMAL(38,18)),
        s.BinanceTradeCount        = b.count
    FROM Payo_Crypto_Market_Staging s
    JOIN RankedStaging rs
        ON rs.CoinGeckoId = s.CoinGeckoId
       AND rs.rn = 1                          -- only the top-ranked coin per symbol
    JOIN Binance b
        ON b.symbol = s.Symbol + @QuoteSuffix
    WHERE s.VsCurrency = 'usd';                -- Binance pairs are USD-quoted; skip other currencies
END

GO
