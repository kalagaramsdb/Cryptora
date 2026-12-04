-- Defaults / foreign keys / check constraints for [dbo].[Payo_User_Security_Pins]
ALTER TABLE [dbo].[Payo_User_Security_Pins]  WITH CHECK ADD  CONSTRAINT [FK_Payo_User_Security_Pins_Payo_Users_Registration] FOREIGN KEY([userid])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
ON DELETE CASCADE
GO

ALTER TABLE [dbo].[Payo_User_Security_Pins] CHECK CONSTRAINT [FK_Payo_User_Security_Pins_Payo_Users_Registration]
GO
