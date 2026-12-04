-- Defaults / foreign keys / check constraints for [dbo].[Payo_Deposit_Approvals]
ALTER TABLE [dbo].[Payo_Deposit_Approvals]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Deposit_Approvals_Payo_Ledger_Entries] FOREIGN KEY([ledger_transaction_id])
REFERENCES [dbo].[Payo_Ledger_Entries] ([ledger_entry_id])
GO

ALTER TABLE [dbo].[Payo_Deposit_Approvals] CHECK CONSTRAINT [FK_Payo_Deposit_Approvals_Payo_Ledger_Entries]
GO

ALTER TABLE [dbo].[Payo_Deposit_Approvals]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Deposit_Approvals_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Deposit_Approvals] CHECK CONSTRAINT [FK_Payo_Deposit_Approvals_Payo_Users_Registration]
GO

ALTER TABLE [dbo].[Payo_Deposit_Approvals]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Deposit_Approvals_Payo_Wallets] FOREIGN KEY([wallet_id])
REFERENCES [dbo].[Payo_Wallets] ([wallet_id])
GO

ALTER TABLE [dbo].[Payo_Deposit_Approvals] CHECK CONSTRAINT [FK_Payo_Deposit_Approvals_Payo_Wallets]
GO
