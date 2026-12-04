/****** Object:  Table [dbo].[Payo_Deposit_Approvals]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Deposit_Approvals](
	[deposit_id] [bigint] IDENTITY(1,1) NOT NULL,
	[deposit_uuid] [bigint] NOT NULL,
	[user_id] [bigint] NOT NULL,
	[wallet_id] [bigint] NOT NULL,
	[source_address] [nvarchar](500) NOT NULL,
	[amount] [decimal](38, 18) NOT NULL,
	[bonous_amount] [decimal](38, 18) NOT NULL,
	[fee_amount] [decimal](38, 18) NULL,
	[status] [varchar](20) NOT NULL,
	[requires_manual_review] [varchar](20) NOT NULL,
	[approved_by] [varchar](150) NOT NULL,
	[approved_by_name] [varchar](500) NOT NULL,
	[ledger_transaction_id] [bigint] NOT NULL,
	[created_on] [datetime] NOT NULL,
	[updated_on] [datetime] NOT NULL,
 CONSTRAINT [PK_Payo_Deposit_Approvals] PRIMARY KEY CLUSTERED 
(
	[deposit_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [IX_Payo_Deposit_Approvals] UNIQUE NONCLUSTERED 
(
	[deposit_uuid] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
