/****** Object:  Table [dbo].[CoinMarketSnapshot]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[CoinMarketSnapshot](
	[SnapshotId] [bigint] IDENTITY(1,1) NOT NULL,
	[CoinId] [int] NOT NULL,
	[Price] [decimal](38, 18) NOT NULL,
	[PriceChange24h] [decimal](38, 18) NULL,
	[PriceChangePercentage24h] [decimal](10, 4) NULL,
	[Volume24h] [decimal](38, 2) NULL,
	[MarketCap] [decimal](38, 2) NULL,
	[High24h] [decimal](38, 18) NULL,
	[Low24h] [decimal](38, 18) NULL,
	[LastUpdateEpochMs] [bigint] NULL,
	[CapturedAt] [datetime2](3) NOT NULL,
PRIMARY KEY CLUSTERED 
(
	[SnapshotId] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
