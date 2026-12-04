/****** Object:  Table [dbo].[Payo_User_Security_Pins]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_User_Security_Pins](
	[pinind] [bigint] IDENTITY(1,1) NOT NULL,
	[userid] [bigint] NULL,
	[mpin] [varbinary](max) NULL,
	[mpin_enabled] [varchar](10) NULL,
	[mpin_created_on] [datetime] NULL,
	[mpin_last_used_on] [datetime] NULL,
	[mpin_locked_untill] [datetime] NULL,
	[mpin_failed_attempts] [bigint] NULL,
	[tpin] [varbinary](max) NULL,
	[tpin_enabled] [varchar](10) NULL,
	[tpin_created_on] [datetime] NULL,
	[tpin_last_used_on] [datetime] NULL,
	[tpin_locked_untill] [datetime] NULL,
	[tpin_failed_attempts] [bigint] NULL,
	[created_on] [datetime] NULL,
	[updated_on] [datetime] NULL,
 CONSTRAINT [PK_Payo_User_Security_Pins] PRIMARY KEY CLUSTERED 
(
	[pinind] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
