/****** Object:  Table [dbo].[Payo_Crypto_OrderBook_Latest]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Crypto_OrderBook_Latest](
	[Symbol] [nvarchar](50) NOT NULL,
	[BidsJson] [nvarchar](max) NOT NULL,
	[AsksJson] [nvarchar](max) NOT NULL,
	[Spread] [decimal](18, 8) NULL,
	[MidPrice] [decimal](18, 8) NULL,
	[UpdatedAtUtc] [datetime2](7) NOT NULL,
PRIMARY KEY CLUSTERED 
(
	[Symbol] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
