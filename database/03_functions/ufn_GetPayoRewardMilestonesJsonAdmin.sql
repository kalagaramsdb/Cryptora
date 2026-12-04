/****** Object:  UserDefinedFunction [dbo].[ufn_GetPayoRewardMilestonesJsonAdmin]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Author:       Venkata Ramana
-- Created:      2026-09-17
-- Modified By:  Venkata Ramana
-- Modified:     2026-09-17
-- Description:  Returns Payo Reward Milestone data as a JSON array string.
--               If @milestone_id = 0, returns all active milestones;
--               otherwise returns only the matching milestone.
--
-- Returns:      NVARCHAR(MAX) JSON array (NULL if no rows match)
--
-- Change Log:
--   1. [BUG FIX] Added @milestone_id parameter — previously this function
--      took no parameters and always returned every active milestone,
--      so the calling procedure had no way to filter by a single id.
--   2. [FIX] JSON_QUERY() wraps EligibilityConditions so it embeds as a
--      nested JSON object/array instead of being double-encoded as a
--      quoted string.
-- =============================================
CREATE   FUNCTION [dbo].[ufn_GetPayoRewardMilestonesJsonAdmin]
(
    @milestone_id BIGINT = 0
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @json NVARCHAR(MAX);

    SELECT @json = (
        SELECT
            s.milestone_id                                                     AS MilestoneId,
            s.milestone_amount                                                 AS MilestoneAmount,
            s.partner_level_name                                               AS PartnerLevelName,
            s.slab_max_amount                                                  AS SlabMaxAmount,
            s.slab_min_amount                                                  AS SlabMinAmount,
            s.slab_rate_percent                                                AS SlabRatePercent,
            s.completion_bonus_percent                                         AS CompletionBonusPercent,
            ISNULL(b.partner_level_name, 'N/A')                                AS CompletionBonusBaseLevel,
            s.completion_bonus_base_amount                                     AS CompletionBonusBaseAmount,
            ISNULL(s.milestone_reward_label, 'N/A')                            AS MilestoneLabel,
            ISNULL(TRY_CAST(s.milestone_reward_value AS VARCHAR(100)), 'N/A')  AS MilestoneRewardValue,
            ISNULL(c.currancy_name, 'N/A')                                     AS MilestoneCurrency,
            JSON_QUERY(s.eligibility_conditions)                               AS EligibilityConditions,
            s.settlement_period_days                                           AS SettlementPeriodDays,
            ISNULL(TRY_CAST(s.max_payout_amount AS VARCHAR(1500)), 'N/A')      AS MaxPayout
        FROM dbo.Payo_Reward_Milestones AS s WITH (NOLOCK)
        LEFT JOIN dbo.Payo_Reward_Milestones AS b WITH (NOLOCK)
            ON b.milestone_id = s.completion_bonus_base_milestone_id
        LEFT JOIN dbo.Payo_Currencies AS c WITH (NOLOCK)
            ON  c.currency_id = s.currency_code
            AND c.isactive   = 'A'
        WHERE s.is_active = 'A'
          AND (@milestone_id = 0 OR s.milestone_id = @milestone_id)
        FOR JSON PATH
    );

    RETURN @json;
END;
GO
