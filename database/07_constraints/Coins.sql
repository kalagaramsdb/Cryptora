-- Defaults / foreign keys / check constraints for [dbo].[Coins]
ALTER TABLE [dbo].[Coins] ADD  DEFAULT ((1)) FOR [IsActive]
GO

ALTER TABLE [dbo].[Coins] ADD  DEFAULT (sysutcdatetime()) FOR [CreatedAt]
GO

ALTER TABLE [dbo].[Coins] ADD  DEFAULT (sysutcdatetime()) FOR [UpdatedAt]
GO
