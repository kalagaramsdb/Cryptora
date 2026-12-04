-- Defaults / foreign keys / check constraints for [dbo].[Payo_Wallets]
ALTER TABLE [dbo].[Payo_Wallets]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Wallets_Payo_Currencies] FOREIGN KEY([currency_code])
REFERENCES [dbo].[Payo_Currencies] ([currency_id])
GO

ALTER TABLE [dbo].[Payo_Wallets] CHECK CONSTRAINT [FK_Payo_Wallets_Payo_Currencies]
GO

ALTER TABLE [dbo].[Payo_Wallets]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Wallets_Payo_Users_Registration] FOREIGN KEY([userid])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
ON DELETE CASCADE
GO

ALTER TABLE [dbo].[Payo_Wallets] CHECK CONSTRAINT [FK_Payo_Wallets_Payo_Users_Registration]
GO
