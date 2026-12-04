-- Defaults / foreign keys / check constraints for [dbo].[Payo_User_Notification_Preferences]
ALTER TABLE [dbo].[Payo_User_Notification_Preferences]  WITH CHECK ADD  CONSTRAINT [FK_Payo_user_notification_preferences_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_User_Notification_Preferences] CHECK CONSTRAINT [FK_Payo_user_notification_preferences_Payo_Users_Registration]
GO
