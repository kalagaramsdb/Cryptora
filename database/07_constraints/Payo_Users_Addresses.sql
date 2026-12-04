-- Defaults / foreign keys / check constraints for [dbo].[Payo_Users_Addresses]
ALTER TABLE [dbo].[Payo_Users_Addresses]  WITH CHECK ADD  CONSTRAINT [FK_payo_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Users_Addresses] CHECK CONSTRAINT [FK_payo_Payo_Users_Registration]
GO
