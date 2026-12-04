/****** Object:  Table [dbo].[Payo_Deposit_Requests]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Deposit_Requests](
	[deposit_id] [bigint] IDENTITY(1,1) NOT NULL,
	[deposti_uid] [nvarchar](100) NULL,
	[user_id] [bigint] NULL,
	[wallet_id] [bigint] NULL,
	[gateway_id] [bigint] NOT NULL,
	[IdempotencyKey] [varchar](150) NULL,
	[gateway_order_id] [varchar](500) NULL,
	[gateway_paymet_id] [varchar](500) NULL,
	[requested_amount] [decimal](38, 18) NULL,
	[currency_code] [bigint] NULL,
	[status] [varchar](20) NULL,
	[failure_reason] [nvarchar](500) NULL,
	[ledger_transaction_id] [bigint] NULL,
	[created_on] [datetime] NULL,
	[updated_on] [datetime] NULL,
	[user_transaction_id] [varchar](150) NULL,
 CONSTRAINT [PK_Payo_Deposit_Requests] PRIMARY KEY CLUSTERED 
(
	[deposit_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [ConstraintName] UNIQUE NONCLUSTERED 
(
	[deposti_uid] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [IX_Payo_Deposit_Requests] UNIQUE NONCLUSTERED 
(
	[user_id] ASC,
	[IdempotencyKey] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
