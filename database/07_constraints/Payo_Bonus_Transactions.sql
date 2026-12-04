-- Defaults / foreign keys / check constraints for [dbo].[Payo_Bonus_Transactions]
ALTER TABLE [dbo].[Payo_Bonus_Transactions] ADD  DEFAULT ('INR') FOR [currency_code]
GO

ALTER TABLE [dbo].[Payo_Bonus_Transactions] ADD  DEFAULT ('PENDING') FOR [status]
GO

ALTER TABLE [dbo].[Payo_Bonus_Transactions] ADD  DEFAULT (getdate()) FOR [created_on]
GO

ALTER TABLE [dbo].[Payo_Bonus_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_BonusTxn_Award] FOREIGN KEY([award_id])
REFERENCES [dbo].[Payo_User_Bonus_Awards] ([award_id])
GO

ALTER TABLE [dbo].[Payo_Bonus_Transactions] CHECK CONSTRAINT [FK_BonusTxn_Award]
GO

ALTER TABLE [dbo].[Payo_Bonus_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_BonusTxn_User] FOREIGN KEY([userid])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Bonus_Transactions] CHECK CONSTRAINT [FK_BonusTxn_User]
GO
