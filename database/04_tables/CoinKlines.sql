/****** Object:  Table [dbo].[CoinKlines]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[CoinKlines](
	[KlineId] [bigint] IDENTITY(1,1) NOT NULL,
	[CoinId] [int] NOT NULL,
	[Interval] [varchar](5) NOT NULL,
	[OpenTime] [bigint] NOT NULL,
	[OpenPrice] [decimal](38, 18) NOT NULL,
	[HighPrice] [decimal](38, 18) NOT NULL,
	[LowPrice] [decimal](38, 18) NOT NULL,
	[ClosePrice] [decimal](38, 18) NOT NULL,
	[Volume] [decimal](38, 8) NULL,
	[CloseTime] [bigint] NULL,
	[QuoteAssetVolume] [decimal](38, 8) NULL,
	[NumberOfTrades] [int] NULL,
	[CreatedAt] [datetime2](3) NOT NULL,
PRIMARY KEY CLUSTERED 
(
	[KlineId] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [UQ_Kline] UNIQUE NONCLUSTERED 
(
	[CoinId] ASC,
	[Interval] ASC,
	[OpenTime] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
