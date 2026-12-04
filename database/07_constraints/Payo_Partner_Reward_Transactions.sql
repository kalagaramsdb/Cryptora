-- Defaults / foreign keys / check constraints for [dbo].[Payo_Partner_Reward_Transactions]
ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions] ADD  DEFAULT ('PENDING') FOR [status]
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions] ADD  DEFAULT (getdate()) FOR [created_on]
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PRT_Achievement] FOREIGN KEY([achievement_id])
REFERENCES [dbo].[Payo_Partner_Milestone_Achievements] ([achievement_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions] CHECK CONSTRAINT [FK_Payo_PRT_Achievement]
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PRT_ApprovedBy] FOREIGN KEY([approved_by_admin_id])
REFERENCES [dbo].[Payo_Admins] ([admin_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions] CHECK CONSTRAINT [FK_Payo_PRT_ApprovedBy]
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PRT_LedgerEntry] FOREIGN KEY([ledger_entry_id])
REFERENCES [dbo].[Payo_Ledger_Entries] ([ledger_entry_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions] CHECK CONSTRAINT [FK_Payo_PRT_LedgerEntry]
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PRT_Partner] FOREIGN KEY([partner_id])
REFERENCES [dbo].[Payo_Partners] ([partner_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions] CHECK CONSTRAINT [FK_Payo_PRT_Partner]
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PRT_Wallet] FOREIGN KEY([wallet_id])
REFERENCES [dbo].[Payo_Wallets] ([wallet_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Reward_Transactions] CHECK CONSTRAINT [FK_Payo_PRT_Wallet]
GO
