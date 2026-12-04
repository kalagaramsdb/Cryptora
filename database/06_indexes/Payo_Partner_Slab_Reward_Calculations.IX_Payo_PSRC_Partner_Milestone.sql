/****** Object:  Index [IX_Payo_PSRC_Partner_Milestone]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE NONCLUSTERED INDEX [IX_Payo_PSRC_Partner_Milestone] ON [dbo].[Payo_Partner_Slab_Reward_Calculations]
(
	[partner_id] ASC,
	[milestone_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, SORT_IN_TEMPDB = OFF, DROP_EXISTING = OFF, ONLINE = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
GO
