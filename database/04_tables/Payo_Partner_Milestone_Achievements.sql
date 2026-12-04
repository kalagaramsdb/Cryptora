/****** Object:  Table [dbo].[Payo_Partner_Milestone_Achievements]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Partner_Milestone_Achievements](
	[achievement_id] [bigint] IDENTITY(1,1) NOT NULL,
	[partner_id] [bigint] NOT NULL,
	[milestone_id] [bigint] NOT NULL,
	[achieved_date] [date] NOT NULL,
	[slab_reward_amount] [decimal](15, 2) NULL,
	[completion_bonus_amount] [decimal](15, 2) NULL,
	[milestone_reward_type] [varchar](50) NULL,
	[milestone_reward_label] [varchar](150) NULL,
	[milestone_reward_status] [varchar](20) NULL,
	[total_cash_reward]  AS ([slab_reward_amount]+[completion_bonus_amount]) PERSISTED,
	[approval_status] [varchar](20) NULL,
	[approved_by_admin_id] [bigint] NULL,
	[approved_on] [datetime] NULL,
	[created_on] [datetime] NULL,
PRIMARY KEY CLUSTERED 
(
	[achievement_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [UQ_Payo_PMA_Partner_Milestone] UNIQUE NONCLUSTERED 
(
	[partner_id] ASC,
	[milestone_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
