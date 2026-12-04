/****** Object:  Table [dbo].[Payo_Crypto_Market_Data]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Crypto_Market_Data](
	[Id] [int] IDENTITY(1,1) NOT NULL,
	[Symbol] [nvarchar](20) NULL,
	[Name] [nvarchar](100) NULL,
	[Price] [decimal](20, 8) NULL,
	[PriceChange24h] [decimal](20, 8) NULL,
	[PriceChangePct24h] [decimal](10, 4) NULL,
	[Volume24h] [decimal](30, 4) NULL,
	[MarketCap] [decimal](30, 2) NULL,
	[High24h] [decimal](20, 8) NULL,
	[Low24h] [decimal](20, 8) NULL,
	[ImageUrl] [nvarchar](500) NULL,
	[Rank] [int] NULL,
	[LastUpdated] [datetime2](7) NULL,
	[InsertedAt] [datetime2](7) NULL,
	[Status] [nvarchar](20) NULL,
PRIMARY KEY CLUSTERED 
(
	[Id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
