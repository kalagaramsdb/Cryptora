/****** Object:  Table [dbo].[Payo_Partner_Reward_Transactions]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Partner_Reward_Transactions](
	[reward_txn_id] [bigint] IDENTITY(1,1) NOT NULL,
	[achievement_id] [bigint] NULL,
	[partner_id] [bigint] NOT NULL,
	[wallet_id] [bigint] NOT NULL,
	[txn_type] [varchar](30) NOT NULL,
	[amount] [decimal](15, 2) NOT NULL,
	[status] [varchar](20) NULL,
	[ledger_entry_id] [bigint] NULL,
	[approved_by_admin_id] [bigint] NULL,
	[approved_on] [datetime] NULL,
	[created_on] [datetime] NULL,
PRIMARY KEY CLUSTERED 
(
	[reward_txn_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
