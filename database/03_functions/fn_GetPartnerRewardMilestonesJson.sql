/****** Object:  UserDefinedFunction [dbo].[fn_GetPartnerRewardMilestonesJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =====================================================================================
-- SECTION 2: MAIN FUNCTION - RETURNS JSON
-- =====================================================================================
-- Returns partner reward milestone records as a JSON array, read directly from
-- Payo_Reward_Milestones. Accepts an optional @PartnerLevelName filter; pass NULL
-- (or omit) to return all partner levels.
--
-- Note on WITH (NOLOCK): retained to match the original query's behavior. It
-- allows dirty reads (uncommitted data may be included), which can matter for
-- financial/reward figures. Remove the hint below if that risk isn't acceptable.
--
-- Note on eligibility_conditions: wrapped in JSON_QUERY() so it's embedded as a
-- nested JSON object rather than a re-escaped string. Assumes the column always
-- contains valid JSON; if not guaranteed, wrap with ISJSON() checks.
--
-- Note on placeholders: PartnerLevel, CompletionBonus, and RewardType all show
-- 'N/A' when the underlying value is missing/blank/zero.
-- =====================================================================================

CREATE   FUNCTION [dbo].[fn_GetPartnerRewardMilestonesJson]
(
    @PartnerLevelName VARCHAR(100) = NULL   -- Optional filter; NULL returns all levels
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @ResultJson NVARCHAR(MAX);
    DECLARE @FinalJson  NVARCHAR(MAX);

    SELECT @ResultJson = (
        SELECT
            dbo.fn_FormatIndianCurrencyUnit(milestone_amount) AS MilestoneAchieved,

            ISNULL(NULLIF(partner_level_name, ''), 'N/A') AS PartnerLevel,

            CONCAT(
                dbo.fn_FormatIndianCurrencyUnit(slab_min_amount),
                ' - ',
                dbo.fn_FormatIndianCurrencyUnit(slab_max_amount)
            ) AS BusinessSlab,

            CONCAT(slab_rate_percent, '%') AS SlabRate,

            CASE
                WHEN completion_bonus_percent IS NULL
                     OR completion_bonus_percent = 0
                     OR completion_bonus_base_amount IS NULL
                    THEN 'N/A'
                ELSE CONCAT(
                    completion_bonus_percent,
                    '% on first ',
                    dbo.fn_FormatIndianCurrencyUnit(completion_bonus_base_amount)
                )
            END AS CompletionBonus,

            JSON_QUERY(eligibility_conditions) AS eligibility_conditions,

            ISNULL(NULLIF(milestone_reward_label, ''), 'N/A') AS RewardType

        FROM dbo.Payo_Reward_Milestones WITH (NOLOCK)
        WHERE (@PartnerLevelName IS NULL OR partner_level_name = @PartnerLevelName) and is_active = 'A'
        FOR JSON PATH
    );

    -- fn_BuildStatusResponseJSON can't be reused here: its 3rd parameter is
    -- typed INT (@ErrorNumber), not a data payload, so it can't carry this
    -- array (same class of issue fixed in usp_GetWalletDetails). Instead,
    -- build a matching Status/Message envelope directly, with the array
    -- nested under Data. JSON_QUERY() embeds @ResultJson as raw JSON rather
    -- than re-escaping it as a string.
    SELECT @FinalJson = (
        SELECT
            '200'      AS Status,
            'Success'  AS Message,
            JSON_QUERY(ISNULL(@ResultJson, '[]')) AS Data
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN @FinalJson;
END;
GO
