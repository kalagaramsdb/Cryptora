-- Defaults / foreign keys / check constraints for [dbo].[Payo_Partners]
ALTER TABLE [dbo].[Payo_Partners] ADD  DEFAULT ((0)) FOR [total_business_amount]
GO

ALTER TABLE [dbo].[Payo_Partners] ADD  DEFAULT ('ACTIVE') FOR [status]
GO

ALTER TABLE [dbo].[Payo_Partners] ADD  DEFAULT (getdate()) FOR [created_on]
GO

ALTER TABLE [dbo].[Payo_Partners] ADD  DEFAULT (getdate()) FOR [updated_on]
GO

ALTER TABLE [dbo].[Payo_Partners]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Partners_CurrentMilestone] FOREIGN KEY([current_milestone_id])
REFERENCES [dbo].[Payo_Reward_Milestones] ([milestone_id])
GO

ALTER TABLE [dbo].[Payo_Partners] CHECK CONSTRAINT [FK_Payo_Partners_CurrentMilestone]
GO

ALTER TABLE [dbo].[Payo_Partners]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Partners_User] FOREIGN KEY([userid])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Partners] CHECK CONSTRAINT [FK_Payo_Partners_User]
GO
