-- Defaults / foreign keys / check constraints for [dbo].[Payo_Admin_Role_Permissions]
ALTER TABLE [dbo].[Payo_Admin_Role_Permissions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Admin_Role_Permissions_Payo_admin_roles] FOREIGN KEY([role_id])
REFERENCES [dbo].[Payo_Admin_Roles] ([role_id])
GO

ALTER TABLE [dbo].[Payo_Admin_Role_Permissions] CHECK CONSTRAINT [FK_Payo_Admin_Role_Permissions_Payo_admin_roles]
GO
