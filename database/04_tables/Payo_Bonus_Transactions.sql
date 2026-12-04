/****** Object:  Table [dbo].[Payo_Bonus_Transactions]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Bonus_Transactions](
	[bonus_txn_id] [bigint] IDENTITY(1,1) NOT NULL,
	[award_id] [bigint] NOT NULL,
	[userid] [bigint] NOT NULL,
	[amount] [decimal](18, 2) NOT NULL,
	[currency_code] [varchar](10) NOT NULL,
	[status] [varchar](20) NOT NULL,
	[wallet_txn_ref_id] [bigint] NULL,
	[created_on] [datetime] NOT NULL,
	[processed_on] [datetime] NULL,
	[failure_reason] [varchar](500) NULL,
	[bonus_txn_uid] [varchar](300) NULL,
PRIMARY KEY CLUSTERED 
(
	[bonus_txn_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
