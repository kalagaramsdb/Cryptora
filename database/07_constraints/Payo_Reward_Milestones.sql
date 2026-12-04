-- Defaults / foreign keys / check constraints for [dbo].[Payo_Reward_Milestones]
ALTER TABLE [dbo].[Payo_Reward_Milestones] ADD  DEFAULT ((0)) FOR [completion_bonus_percent]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] ADD  DEFAULT ((207)) FOR [currency_code]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] ADD  DEFAULT ((0)) FOR [settlement_period_days]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] ADD  DEFAULT ('A') FOR [is_active]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] ADD  DEFAULT (getdate()) FOR [created_on]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] ADD  DEFAULT (getdate()) FOR [updated_on]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones]  WITH CHECK ADD  CONSTRAINT [FK_Payo_RewardMilestones_Base] FOREIGN KEY([completion_bonus_base_milestone_id])
REFERENCES [dbo].[Payo_Reward_Milestones] ([milestone_id])
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] CHECK CONSTRAINT [FK_Payo_RewardMilestones_Base]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones]  WITH CHECK ADD  CONSTRAINT [FK_Payo_RewardMilestones_CreatedBy] FOREIGN KEY([created_by_admin_id])
REFERENCES [dbo].[Payo_Admins] ([admin_id])
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] CHECK CONSTRAINT [FK_Payo_RewardMilestones_CreatedBy]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones]  WITH CHECK ADD  CONSTRAINT [FK_Payo_RewardMilestones_Currency] FOREIGN KEY([currency_code])
REFERENCES [dbo].[Payo_Currencies] ([currency_id])
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] CHECK CONSTRAINT [FK_Payo_RewardMilestones_Currency]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones]  WITH CHECK ADD  CONSTRAINT [FK_Payo_RewardMilestones_UpdatedBy] FOREIGN KEY([updated_by_admin_id])
REFERENCES [dbo].[Payo_Admins] ([admin_id])
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] CHECK CONSTRAINT [FK_Payo_RewardMilestones_UpdatedBy]
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones]  WITH CHECK ADD  CONSTRAINT [CK_Payo_RewardMilestones_EligibilityJSON] CHECK  (([eligibility_conditions] IS NULL OR isjson([eligibility_conditions])=(1)))
GO

ALTER TABLE [dbo].[Payo_Reward_Milestones] CHECK CONSTRAINT [CK_Payo_RewardMilestones_EligibilityJSON]
GO
