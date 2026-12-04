-- Defaults / foreign keys / check constraints for [dbo].[Payo_Security_Events]
ALTER TABLE [dbo].[Payo_Security_Events]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Security_Events_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Security_Events] CHECK CONSTRAINT [FK_Payo_Security_Events_Payo_Users_Registration]
GO
