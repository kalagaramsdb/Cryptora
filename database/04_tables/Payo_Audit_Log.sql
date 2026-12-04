/****** Object:  Table [dbo].[Payo_Audit_Log]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Audit_Log](
	[audit_id] [bigint] IDENTITY(1,1) NOT NULL,
	[entity_type] [varchar](50) NOT NULL,
	[entity_id] [bigint] NOT NULL,
	[action] [varchar](50) NOT NULL,
	[field_name] [varchar](100) NULL,
	[old_value] [nvarchar](500) NULL,
	[new_value] [nvarchar](500) NULL,
	[performed_by] [bigint] NULL,
	[performed_on] [datetime] NOT NULL,
	[ip_address] [varchar](45) NULL,
	[notes] [nvarchar](1000) NULL,
 CONSTRAINT [PK_audit_log] PRIMARY KEY CLUSTERED 
(
	[audit_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
