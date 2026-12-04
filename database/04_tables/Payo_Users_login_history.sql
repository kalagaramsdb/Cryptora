/****** Object:  Table [dbo].[Payo_Users_login_history]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Users_login_history](
	[login_id] [bigint] IDENTITY(1,1) NOT NULL,
	[user_id] [bigint] NOT NULL,
	[ip_address] [varchar](50) NULL,
	[device_info] [varchar](500) NULL,
	[location] [varchar](200) NULL,
	[status] [varchar](20) NULL,
	[failure_reason] [varchar](20) NULL,
	[login_at] [datetime] NOT NULL,
 CONSTRAINT [PK_Payo_Users_login_history] PRIMARY KEY CLUSTERED 
(
	[login_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
