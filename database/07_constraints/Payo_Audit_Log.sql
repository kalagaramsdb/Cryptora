-- Defaults / foreign keys / check constraints for [dbo].[Payo_Audit_Log]
ALTER TABLE [dbo].[Payo_Audit_Log] ADD  DEFAULT (getdate()) FOR [performed_on]
GO
