/****** Object:  Table [dbo].[Payo_Users_Registration]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Users_Registration](
	[userid] [bigint] IDENTITY(1,1) NOT NULL,
	[mobile_country_code] [varchar](10) NULL,
	[full_name] [varchar](5000) NULL,
	[country_id] [varchar](100) NULL,
	[referral_code] [varchar](500) NULL,
	[referred_by_userid] [bigint] NULL,
	[KYC_status_id] [bigint] NULL,
	[is_mobile_verified] [varchar](20) NULL,
	[isactive] [varchar](10) NULL,
	[issuspended] [varchar](10) NULL,
	[suspension_reason] [varchar](500) NULL,
	[last_login_at] [datetime] NULL,
	[last_login_ip] [varchar](50) NULL,
	[deleted_on] [datetime] NULL,
	[closure_reason] [varchar](500) NULL,
	[created_on] [datetime] NULL,
	[updated_on] [datetime] NULL,
	[email_address] [varbinary](max) NULL,
	[mobile] [varbinary](max) NULL,
	[user_password] [varbinary](max) NULL,
	[username] [varbinary](max) NULL,
	[is_otp_verified_for_registration] [varchar](10) NULL,
 CONSTRAINT [PK_Payo_Users_Registration] PRIMARY KEY CLUSTERED 
(
	[userid] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
