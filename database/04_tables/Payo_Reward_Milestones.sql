/****** Object:  Table [dbo].[Payo_Reward_Milestones]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Reward_Milestones](
	[milestone_id] [bigint] IDENTITY(1,1) NOT NULL,
	[sequence_order] [int] NOT NULL,
	[milestone_amount] [decimal](15, 2) NOT NULL,
	[partner_level_name] [varchar](100) NOT NULL,
	[slab_min_amount] [decimal](15, 2) NOT NULL,
	[slab_max_amount] [decimal](15, 2) NULL,
	[slab_rate_percent] [decimal](5, 2) NOT NULL,
	[completion_bonus_percent] [decimal](5, 2) NULL,
	[completion_bonus_base_milestone_id] [bigint] NULL,
	[completion_bonus_base_amount] [decimal](15, 2) NULL,
	[milestone_reward_type] [varchar](50) NULL,
	[milestone_reward_label] [varchar](150) NULL,
	[milestone_reward_value] [decimal](15, 2) NULL,
	[currency_code] [bigint] NOT NULL,
	[eligibility_conditions] [nvarchar](max) NULL,
	[settlement_period_days] [int] NULL,
	[max_payout_amount] [decimal](15, 2) NULL,
	[is_active] [varchar](1) NULL,
	[created_on] [datetime] NULL,
	[created_by_admin_id] [bigint] NULL,
	[updated_on] [datetime] NULL,
	[updated_by_admin_id] [bigint] NULL,
PRIMARY KEY CLUSTERED 
(
	[milestone_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
UNIQUE NONCLUSTERED 
(
	[sequence_order] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
