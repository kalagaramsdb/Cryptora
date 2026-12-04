-- Defaults / foreign keys / check constraints for [dbo].[Payo_Withdrawal_Requests]
ALTER TABLE [dbo].[Payo_Withdrawal_Requests]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Withdrawal_Requests_Payo_Ledger_Transactions] FOREIGN KEY([ledger_transaction_id])
REFERENCES [dbo].[Payo_Ledger_Transactions] ([ledger_txn_id])
GO

ALTER TABLE [dbo].[Payo_Withdrawal_Requests] CHECK CONSTRAINT [FK_Payo_Withdrawal_Requests_Payo_Ledger_Transactions]
GO

ALTER TABLE [dbo].[Payo_Withdrawal_Requests]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Withdrawal_Requests_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Withdrawal_Requests] CHECK CONSTRAINT [FK_Payo_Withdrawal_Requests_Payo_Users_Registration]
GO

ALTER TABLE [dbo].[Payo_Withdrawal_Requests]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Withdrawal_Requests_Payo_Wallets] FOREIGN KEY([wallet_id])
REFERENCES [dbo].[Payo_Wallets] ([wallet_id])
GO

ALTER TABLE [dbo].[Payo_Withdrawal_Requests] CHECK CONSTRAINT [FK_Payo_Withdrawal_Requests_Payo_Wallets]
GO
