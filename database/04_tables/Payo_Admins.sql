/****** Object:  Table [dbo].[Payo_Admins]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Admins](
	[admin_id] [bigint] IDENTITY(1,1) NOT NULL,
	[admin_uid] [varchar](50) NULL,
	[email] [varchar](100) NULL,
	[first_name] [varchar](100) NULL,
	[last_name] [varchar](100) NULL,
	[role_id] [bigint] NULL,
	[admin_password] [varbinary](max) NULL,
	[department] [varchar](500) NULL,
	[mobile_number] [varbinary](max) NULL,
	[isActive] [varchar](20) NULL,
	[created_on] [datetime] NULL,
	[updated_on] [datetime] NULL,
 CONSTRAINT [PK_Payo_admins] PRIMARY KEY CLUSTERED 
(
	[admin_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
