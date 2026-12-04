/****** Object:  Table [dbo].[Payo_Partner_Settlements]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Partner_Settlements](
	[settlement_id] [bigint] IDENTITY(1,1) NOT NULL,
	[partner_id] [bigint] NOT NULL,
	[wallet_id] [bigint] NOT NULL,
	[settlement_period_start] [date] NOT NULL,
	[settlement_period_end] [date] NOT NULL,
	[total_amount] [decimal](15, 2) NOT NULL,
	[payout_status] [varchar](20) NULL,
	[payout_date] [date] NULL,
	[payout_reference] [varchar](150) NULL,
	[created_on] [datetime] NULL,
PRIMARY KEY CLUSTERED 
(
	[settlement_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
