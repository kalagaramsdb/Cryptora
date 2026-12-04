/****** Object:  Table [dbo].[Payo_Withdrawal_Requests]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Withdrawal_Requests](
	[withdrawal_id] [bigint] IDENTITY(1,1) NOT NULL,
	[withdrawal_uuid] [uniqueidentifier] NOT NULL,
	[user_id] [bigint] NOT NULL,
	[wallet_id] [bigint] NOT NULL,
	[destination_address] [nvarchar](500) NOT NULL,
	[amount] [decimal](38, 18) NOT NULL,
	[fee_amount] [decimal](38, 18) NOT NULL,
	[status] [varchar](20) NOT NULL,
	[requires_manual_review] [varchar](20) NOT NULL,
	[approved_by] [bigint] NOT NULL,
	[approved_on] [datetime] NOT NULL,
	[ledger_transaction_id] [bigint] NOT NULL,
	[created_on] [datetime] NOT NULL,
	[updated_on] [datetime] NOT NULL,
 CONSTRAINT [PK_Payo_Withdrawal_Requests] PRIMARY KEY CLUSTERED 
(
	[withdrawal_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [IX_Payo_Withdrawal_Requests] UNIQUE NONCLUSTERED 
(
	[withdrawal_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
SET ANSI_PADDING ON
GO
