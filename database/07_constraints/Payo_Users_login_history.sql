-- Defaults / foreign keys / check constraints for [dbo].[Payo_Users_login_history]
ALTER TABLE [dbo].[Payo_Users_login_history]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Users_login_history_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Users_login_history] CHECK CONSTRAINT [FK_Payo_Users_login_history_Payo_Users_Registration]
GO
