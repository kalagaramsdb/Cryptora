/****** Object:  Table [dbo].[Payo_Withdrawal_Approvals]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Withdrawal_Approvals](
	[approval_id] [bigint] IDENTITY(1,1) NOT NULL,
	[withdrawal_id] [bigint] NOT NULL,
	[approvar_user_id] [bigint] NOT NULL,
	[approvar_name] [varchar](200) NOT NULL,
	[decision] [varchar](20) NOT NULL,
	[notes] [text] NOT NULL,
	[decided_on] [datetime] NOT NULL,
 CONSTRAINT [PK_Payo_Withdrawal_Approvals] PRIMARY KEY CLUSTERED 
(
	[approval_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [IX_Payo_Withdrawal_Approvals] UNIQUE NONCLUSTERED 
(
	[withdrawal_id] ASC,
	[approvar_user_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
