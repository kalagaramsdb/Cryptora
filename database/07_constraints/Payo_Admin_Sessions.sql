-- Defaults / foreign keys / check constraints for [dbo].[Payo_Admin_Sessions]
ALTER TABLE [dbo].[Payo_Admin_Sessions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_admin_sessions_Payo_admins] FOREIGN KEY([admin_id])
REFERENCES [dbo].[Payo_Admins] ([admin_id])
GO

ALTER TABLE [dbo].[Payo_Admin_Sessions] CHECK CONSTRAINT [FK_Payo_admin_sessions_Payo_admins]
GO
