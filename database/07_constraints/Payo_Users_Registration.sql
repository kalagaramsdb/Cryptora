-- Defaults / foreign keys / check constraints for [dbo].[Payo_Users_Registration]
ALTER TABLE [dbo].[Payo_Users_Registration]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Users_Registration_Payo_Users_Registration] FOREIGN KEY([referred_by_userid])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Users_Registration] CHECK CONSTRAINT [FK_Payo_Users_Registration_Payo_Users_Registration]
GO
