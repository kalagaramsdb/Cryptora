-- Defaults / foreign keys / check constraints for [dbo].[Payo_Withdrawal_Approvals]
ALTER TABLE [dbo].[Payo_Withdrawal_Approvals]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Withdrawal_Approvals_Payo_Admins] FOREIGN KEY([approval_id])
REFERENCES [dbo].[Payo_Admins] ([admin_id])
GO

ALTER TABLE [dbo].[Payo_Withdrawal_Approvals] CHECK CONSTRAINT [FK_Payo_Withdrawal_Approvals_Payo_Admins]
GO

ALTER TABLE [dbo].[Payo_Withdrawal_Approvals]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Withdrawal_Approvals_Payo_Withdrawal_Requests] FOREIGN KEY([withdrawal_id])
REFERENCES [dbo].[Payo_Withdrawal_Requests] ([withdrawal_id])
GO

ALTER TABLE [dbo].[Payo_Withdrawal_Approvals] CHECK CONSTRAINT [FK_Payo_Withdrawal_Approvals_Payo_Withdrawal_Requests]
GO
