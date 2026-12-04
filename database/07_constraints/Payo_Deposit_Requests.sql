-- Defaults / foreign keys / check constraints for [dbo].[Payo_Deposit_Requests]
ALTER TABLE [dbo].[Payo_Deposit_Requests]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Currencies] FOREIGN KEY([currency_code])
REFERENCES [dbo].[Payo_Currencies] ([currency_id])
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests] CHECK CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Currencies]
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Ledger_Transactions] FOREIGN KEY([ledger_transaction_id])
REFERENCES [dbo].[Payo_Ledger_Transactions] ([ledger_txn_id])
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests] CHECK CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Ledger_Transactions]
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Payment_Gateways] FOREIGN KEY([gateway_id])
REFERENCES [dbo].[Payo_Payment_Gateways] ([gateway_id])
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests] CHECK CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Payment_Gateways]
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests] CHECK CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Users_Registration]
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Wallets] FOREIGN KEY([wallet_id])
REFERENCES [dbo].[Payo_Wallets] ([wallet_id])
GO

ALTER TABLE [dbo].[Payo_Deposit_Requests] CHECK CONSTRAINT [FK_Payo_Deposit_Requests_Payo_Wallets]
GO
