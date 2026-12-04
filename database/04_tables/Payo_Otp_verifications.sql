/****** Object:  Table [dbo].[Payo_Otp_verifications]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Otp_verifications](
	[otp_id] [bigint] IDENTITY(1,1) NOT NULL,
	[user_id] [bigint] NULL,
	[identifier] [varchar](500) NOT NULL,
	[otp_type] [varchar](50) NOT NULL,
	[is_used] [bigint] NOT NULL,
	[attempts] [bigint] NOT NULL,
	[expires_at] [datetime] NOT NULL,
	[created_at] [datetime] NOT NULL,
	[otp_hash] [varbinary](max) NULL,
 CONSTRAINT [PK_Payo_Otp_verifications] PRIMARY KEY CLUSTERED 
(
	[otp_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
