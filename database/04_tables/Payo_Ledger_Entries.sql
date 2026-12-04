/****** Object:  Table [dbo].[Payo_Ledger_Entries]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Ledger_Entries](
	[ledger_entry_id] [bigint] IDENTITY(1,1) NOT NULL,
	[ledger_transaction_ID] [bigint] NOT NULL,
	[wallet_id] [bigint] NOT NULL,
	[entry_details] [varchar](250) NULL,
	[amount] [decimal](38, 18) NOT NULL,
	[balance_after] [decimal](38, 18) NOT NULL,
	[credited_on] [datetime] NOT NULL,
	[txn_uid] [varchar](300) NULL,
 CONSTRAINT [PK_Payo_Ledger_Entries] PRIMARY KEY CLUSTERED 
(
	[ledger_entry_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
