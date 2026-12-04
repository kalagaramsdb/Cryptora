-- Defaults / foreign keys / check constraints for [dbo].[Payo_User_KYC_Documents]
ALTER TABLE [dbo].[Payo_User_KYC_Documents]  WITH CHECK ADD  CONSTRAINT [FK_Table_1_Payo_Users_Registration] FOREIGN KEY([userid])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
ON DELETE CASCADE
GO

ALTER TABLE [dbo].[Payo_User_KYC_Documents] CHECK CONSTRAINT [FK_Table_1_Payo_Users_Registration]
GO
