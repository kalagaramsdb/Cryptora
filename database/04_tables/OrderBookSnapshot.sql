/****** Object:  Table [dbo].[OrderBookSnapshot]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[OrderBookSnapshot](
	[OrderBookId] [bigint] IDENTITY(1,1) NOT NULL,
	[CoinId] [int] NOT NULL,
	[Side] [char](3) NOT NULL,
	[Price] [decimal](38, 18) NOT NULL,
	[Quantity] [decimal](38, 8) NOT NULL,
	[CapturedAt] [datetime2](3) NOT NULL,
PRIMARY KEY CLUSTERED 
(
	[OrderBookId] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
