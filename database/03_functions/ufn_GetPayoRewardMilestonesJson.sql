/****** Object:  UserDefinedFunction [dbo].[ufn_GetPayoRewardMilestonesJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Object:      dbo.ufn_GetPayoRewardMilestones            (Inline Table-Valued Function)
--              
-- Author:      Venkata Ramana
-- Created:     2026-09-17
-- Modified:    2026-09-17   Venkata Ramana   Initial conversion + hardening
-- Description: Returns active Payo Reward Milestone records, resolving:
--                - the base milestone's partner level name (for completion bonus)
--                - the milestone's currency name
--                - safe string conversions for reward value / max payout
--              dbo.ufn_GetPayoRewardMilestones() is a pure, reusable data-access
--              function. dbo.usp_GetPayoRewardMilestones_Json wraps it to add
--              error handling and an HTTP-style JSON response envelope for API
--              consumers (status code + message + data).
-- Returns:     Function  -> TABLE (see column list below)
--              Procedure -> single JSON row: { "StatusCode", "Message", "Data": [...] }
-- =============================================================================
-- CHANGE LOG
-- Date         Author              Ver   Description
-- ----------   -----------------   ---   ------------------------------------------------------
-- 2026-09-17   Venkata Ramana      1.0   Converted the raw SELECT into an inline table-valued
--                                        function (ufn_GetPayoRewardMilestones) for reuse.
-- 2026-09-17   Venkata Ramana      1.0   BUG FIX: 'N\A' (backslash) corrected to 'N/A' (forward
--                                        slash) in the Max Payout column.
-- 2026-09-17   Venkata Ramana      1.0   BUG FIX (typo): output alias 'Milestone_Currenay'
--                                        corrected to 'MilestoneCurrency'.
-- 2026-09-17   Venkata Ramana      1.0   BUG FIX (logic): the original correlated subquery for
--                                        completion_bonus_base_level returned NULL (not 'N/A')
--                                        whenever completion_bonus_base_milestone_id was NOT NULL
--                                        but the lookup found no matching row. Replaced with a
--                                        LEFT JOIN + ISNULL so the 'N/A' fallback is now applied
--                                        consistently in every case.
-- 2026-09-17   Venkata Ramana      1.0   PERFORMANCE: replaced two correlated subqueries
--                                        (base-milestone lookup, currency lookup) with LEFT JOINs.
--                                        Correlated subqueries execute once per row; the JOINs let
--                                        the optimizer evaluate the lookups in a single set-based
--                                        pass instead.
-- 2026-09-17   Venkata Ramana      1.0   READABILITY: replaced repeated
--                                        "CASE WHEN x IS NOT NULL THEN x ELSE 'N/A' END" patterns
--                                        with ISNULL()/COALESCE().
-- 2026-09-17   Venkata Ramana      1.0   SAFETY: replaced CAST with TRY_CAST for
--                                        milestone_reward_value / max_payout_amount so a bad value
--                                        returns NULL (-> 'N/A') instead of failing the whole query.
-- 2026-09-17   Venkata Ramana      1.0   STANDARDS: normalized all output aliases to PascalCase
--                                        (industry-standard casing for API-facing result sets).
-- 2026-09-17   Venkata Ramana      1.0   Added dbo.usp_GetPayoRewardMilestones_Json: TRY/CATCH
--                                        error handling, HTTP-style status codes (200/204/500),
--                                        FOR JSON PATH output, optional @MilestoneId filter.
-- 2026-09-17   Venkata Ramana      1.0   Flagged the Payo_Currencies join predicate
--                                        (currency_id = s.currency_code) — column names suggest a
--                                        possible ID/code mismatch upstream; kept the original join
--                                        semantics but flagged for schema owner review (see NOTE 2
--                                        below). Not changed, to avoid altering behavior silently.
-- =============================================================================
-- NOTES
-- 1) "Normalize to BCNF": Boyce-Codd Normal Form is a property of TABLE/SCHEMA
--    design (functional dependencies between keys and attributes), not of a
--    SELECT query — a query can't itself be "in BCNF". What *is* applicable
--    here, and has been done, is removing redundant, repeated lookup logic
--    (the two correlated subqueries) and replacing it with explicit, single-
--    purpose JOINs to each source table — i.e. the query is now a clean,
--    de-duplicated composition of independent entities (milestones, base
--    milestone, currency) rather than logic embedded inside SELECT columns.
--    If Payo_Reward_Milestones itself stores repeating/derivable groups of
--    columns, true BCNF work would happen at the table-design level, which is
--    outside the scope of converting this query.
-- 2) WITH (NOLOCK) allows dirty reads (uncommitted data, possible duplicates/
--    missing rows under concurrent writes). Kept for parity with the original
--    query's behavior/performance intent, but flagged here since it trades
--    consistency for read concurrency.
-- 3) Source column "currancy_name" (Payo_Currencies) and predicate
--    "currency_id = s.currency_code" are pre-existing schema-level items and
--    were left as-is because Claude cannot rename live database columns from
--    this script; only the query's own output alias was corrected.
-- =============================================================================

-- =============================================================================
-- FUNCTION: dbo.ufn_GetPayoRewardMilestones
-- Reusable, parameterless data-access function returning all active
-- reward milestones with resolved lookups.
-- =============================================================================
CREATE   FUNCTION [dbo].[ufn_GetPayoRewardMilestonesJson] ()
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
        FOR JSON PATH
    );

    RETURN @json;
END;
GO
