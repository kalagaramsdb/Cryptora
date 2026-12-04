/****** Object:  Table [dbo].[Payo_Crypto_Market]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Crypto_Market](
	[Market_ID] [bigint] IDENTITY(1,1) NOT NULL,
	[CoinGeckoId] [nvarchar](100) NOT NULL,
	[Symbol] [nvarchar](20) NOT NULL,
	[Name] [nvarchar](200) NULL,
	[Image] [nvarchar](500) NULL,
	[VsCurrency] [nvarchar](10) NOT NULL,
	[CurrentPrice] [decimal](38, 18) NULL,
	[MarketCap] [decimal](38, 2) NULL,
	[MarketCapRank] [int] NULL,
	[TotalVolume] [decimal](38, 2) NULL,
	[High24h] [decimal](38, 18) NULL,
	[Low24h] [decimal](38, 18) NULL,
	[PriceChange24h] [decimal](38, 18) NULL,
	[PriceChangePercent24h] [decimal](18, 6) NULL,
	[MarketCapChange24h] [decimal](38, 2) NULL,
	[MarketCapChangePercent24h] [decimal](18, 6) NULL,
	[CirculatingSupply] [decimal](38, 4) NULL,
	[TotalSupply] [decimal](38, 4) NULL,
	[MaxSupply] [decimal](38, 4) NULL,
	[Ath] [decimal](38, 18) NULL,
	[AthChangePercent] [decimal](18, 6) NULL,
	[AthDate] [datetime2](7) NULL,
	[Atl] [decimal](38, 18) NULL,
	[AtlChangePercent] [decimal](18, 6) NULL,
	[AtlDate] [datetime2](7) NULL,
	[SparklineJson] [nvarchar](max) NULL,
	[LastUpdatedCoinGecko] [datetime2](7) NULL,
	[BinanceSymbolPair] [nvarchar](20) NULL,
	[BinanceLastPrice] [decimal](38, 18) NULL,
	[BinancePriceChange24h] [decimal](38, 18) NULL,
	[BinancePriceChangePct24h] [decimal](18, 6) NULL,
	[BinanceHigh24h] [decimal](38, 18) NULL,
	[BinanceLow24h] [decimal](38, 18) NULL,
	[BinanceVolume24h] [decimal](38, 8) NULL,
	[BinanceQuoteVolume24h] [decimal](38, 8) NULL,
	[BinanceBidPrice] [decimal](38, 18) NULL,
	[BinanceAskPrice] [decimal](38, 18) NULL,
	[BinanceTradeCount] [bigint] NULL,
	[FirstSeenUtc] [datetime2](7) NOT NULL,
	[LastFetchedUtc] [datetime2](7) NOT NULL,
PRIMARY KEY CLUSTERED 
(
	[Market_ID] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [UQ_Market_Coin_Currency] UNIQUE NONCLUSTERED 
(
	[CoinGeckoId] ASC,
	[VsCurrency] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
