/****** Object:  Table [dbo].[Payo_Crypto_Candles]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Crypto_Candles](
	[CandleId] [bigint] IDENTITY(1,1) NOT NULL,
	[Symbol] [nvarchar](50) NOT NULL,
	[Timeframe] [varchar](5) NOT NULL,
	[OpenTimeUtc] [datetime2](3) NOT NULL,
	[OpenPrice] [decimal](18, 8) NOT NULL,
	[HighPrice] [decimal](18, 8) NOT NULL,
	[LowPrice] [decimal](18, 8) NOT NULL,
	[ClosePrice] [decimal](18, 8) NOT NULL,
	[Volume] [decimal](24, 8) NULL,
	[QuoteVolume] [decimal](24, 8) NULL,
	[FetchedAtUtc] [datetime2](7) NOT NULL,
PRIMARY KEY CLUSTERED 
(
	[CandleId] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
