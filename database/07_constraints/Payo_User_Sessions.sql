-- Defaults / foreign keys / check constraints for [dbo].[Payo_User_Sessions]
ALTER TABLE [dbo].[Payo_User_Sessions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_user_Payo_user] FOREIGN KEY([session_id])
REFERENCES [dbo].[Payo_User_Sessions] ([session_id])
GO

ALTER TABLE [dbo].[Payo_User_Sessions] CHECK CONSTRAINT [FK_Payo_user_Payo_user]
GO

ALTER TABLE [dbo].[Payo_User_Sessions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_user_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_User_Sessions] CHECK CONSTRAINT [FK_Payo_user_Payo_Users_Registration]
GO
