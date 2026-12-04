/****** Object:  Table [dbo].[Payo_Payment_Gateways]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Payment_Gateways](
	[gateway_id] [bigint] IDENTITY(1,1) NOT NULL,
	[gatewaycode] [varchar](50) NULL,
	[gateway_name] [nvarchar](500) NULL,
	[isactive] [varchar](20) NULL,
 CONSTRAINT [PK_Payo_Payment_Gateways] PRIMARY KEY CLUSTERED 
(
	[gateway_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
