-- Defaults / foreign keys / check constraints for [dbo].[Payo_User_Bonus_Awards]
ALTER TABLE [dbo].[Payo_User_Bonus_Awards]  WITH CHECK ADD  CONSTRAINT [FK_Payo_User_Bonus_Awards_Payo_Bonus_Schemes] FOREIGN KEY([scheme_id])
REFERENCES [dbo].[Payo_Bonus_Schemes] ([scheme_id])
GO

ALTER TABLE [dbo].[Payo_User_Bonus_Awards] CHECK CONSTRAINT [FK_Payo_User_Bonus_Awards_Payo_Bonus_Schemes]
GO

ALTER TABLE [dbo].[Payo_User_Bonus_Awards]  WITH CHECK ADD  CONSTRAINT [FK_Payo_User_Bonus_Awards_Payo_Users_Registration] FOREIGN KEY([userid])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_User_Bonus_Awards] CHECK CONSTRAINT [FK_Payo_User_Bonus_Awards_Payo_Users_Registration]
GO

ALTER TABLE [dbo].[Payo_User_Bonus_Awards]  WITH CHECK ADD  CONSTRAINT [FK_Payo_User_Bonus_Awards_Payo_Users_Registration1] FOREIGN KEY([related_userid])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_User_Bonus_Awards] CHECK CONSTRAINT [FK_Payo_User_Bonus_Awards_Payo_Users_Registration1]
GO
