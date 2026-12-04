-- Defaults / foreign keys / check constraints for [dbo].[Payo_Ledger_Entries]
ALTER TABLE [dbo].[Payo_Ledger_Entries]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Ledger_Entries_Payo_Ledger_Transactions] FOREIGN KEY([ledger_transaction_ID])
REFERENCES [dbo].[Payo_Ledger_Transactions] ([ledger_txn_id])
GO

ALTER TABLE [dbo].[Payo_Ledger_Entries] CHECK CONSTRAINT [FK_Payo_Ledger_Entries_Payo_Ledger_Transactions]
GO

ALTER TABLE [dbo].[Payo_Ledger_Entries]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Ledger_Entries_Payo_Wallets] FOREIGN KEY([wallet_id])
REFERENCES [dbo].[Payo_Wallets] ([wallet_id])
GO

ALTER TABLE [dbo].[Payo_Ledger_Entries] CHECK CONSTRAINT [FK_Payo_Ledger_Entries_Payo_Wallets]
GO
