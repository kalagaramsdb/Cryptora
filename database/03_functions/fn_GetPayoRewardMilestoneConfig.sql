/****** Object:  UserDefinedFunction [dbo].[fn_GetPayoRewardMilestoneConfig]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE   FUNCTION [dbo].[fn_GetPayoRewardMilestoneConfig] ()
RETURNS NVARCHAR(MAX)
AS
BEGIN

    -----------------------------------------------------------------------
    -- Local variables: one JSON fragment per logical section
    -----------------------------------------------------------------------
    DECLARE @MilestonesJson                 NVARCHAR(MAX);
    DECLARE @CurrenciesJson                 NVARCHAR(MAX);
    DECLARE @MilestoneRewardTypesJson       NVARCHAR(MAX);
    DECLARE @SlabPercentageJson             NVARCHAR(MAX);
    DECLARE @CompletionBonusPercentageJson  NVARCHAR(MAX);
    DECLARE @SettlementPeriodDaysJson       NVARCHAR(MAX);
    DECLARE @Result                         NVARCHAR(MAX);

    -----------------------------------------------------------------------
    -- 1. Reward milestones
    --    FIX: 'N\A' -> 'N/A'
    -----------------------------------------------------------------------
    SELECT @MilestonesJson = (
        SELECT
            sequence_order                                     AS sequenceOrder,
            CASE
                WHEN partner_level_name IS NULL
                  OR partner_level_name = ''
                    THEN 'N/A'
                ELSE partner_level_name
            END                                                 AS partnerLevelName
        FROM dbo.Payo_Reward_Milestones WITH (NOLOCK)
        WHERE is_active = 'A'
        ORDER BY sequence_order ASC
        FOR JSON PATH
    );

    -----------------------------------------------------------------------
    -- 2. Currencies
    --    FIX: removed duplicate currency_code column
    --    FIX: currancy_name (misspelled physical column) aliased correctly
    --    Preferred/default currency (id 207) pinned to the top of the list
    -----------------------------------------------------------------------
    SELECT @CurrenciesJson = (
        SELECT
            currency_id                                        AS currencyId,
            currency_code                                      AS currencyCode,
            currancy_name                                      AS currencyName,   -- source column is misspelled in the table
            iscrypto                                           AS isCrypto
        FROM dbo.Payo_Currencies WITH (NOLOCK)
        WHERE isactive = 'A'
        ORDER BY
            CASE WHEN currency_id = 207 THEN 0 ELSE 1 END,
            currency_id ASC
        FOR JSON PATH
    );

    -----------------------------------------------------------------------
    -- 3. Distinct milestone reward types
    -----------------------------------------------------------------------
    SELECT @MilestoneRewardTypesJson = (
        SELECT DISTINCT
            milestone_reward_type                              AS milestoneRewardType
        FROM dbo.Payo_Reward_Milestones WITH (NOLOCK)
        WHERE is_active = 'A'
        FOR JSON PATH
    );

    -----------------------------------------------------------------------
    -- 4/5. Slab % and completion-bonus % lookup lists
    --      FIX: both lists previously ran an identical, independently
    --      hand-copied GENERATE_SERIES(0,50) - generate the series ONCE
    --      into a table variable and reuse it for both outputs.
    -----------------------------------------------------------------------
    DECLARE @PercentageSeries TABLE (pct_value INT PRIMARY KEY);

    INSERT INTO @PercentageSeries (pct_value)
    SELECT value
    FROM GENERATE_SERIES(0, 50);   -- SQL Server 2022+ / Azure SQL required

    SELECT @SlabPercentageJson = (
        SELECT
            pct_value                                          AS slabPercentageId,
            CONCAT(pct_value, '%')                              AS slabPercentage
        FROM @PercentageSeries
        ORDER BY pct_value ASC
        FOR JSON PATH
    );

    SELECT @CompletionBonusPercentageJson = (
        SELECT
            pct_value                                          AS completionBonusPercentageId,
            CONCAT(pct_value, '%')                              AS completionBonusPercentage
        FROM @PercentageSeries
        ORDER BY pct_value ASC
        FOR JSON PATH
    );

    -----------------------------------------------------------------------
    -- 6. Settlement period (days) lookup list
    --    FIX: settelement_perios_days(_id) -> settlement_period_days(_id)
    -----------------------------------------------------------------------
    DECLARE @SettlementDaysSeries TABLE (day_value INT PRIMARY KEY);

    INSERT INTO @SettlementDaysSeries (day_value)
    SELECT value
    FROM GENERATE_SERIES(1, 30);

    SELECT @SettlementPeriodDaysJson = (
        SELECT
            day_value                                          AS settlementPeriodDaysId,
            CONCAT(day_value, ' - Days')                        AS settlementPeriodDays
        FROM @SettlementDaysSeries
        ORDER BY day_value ASC
        FOR JSON PATH
    );

    -----------------------------------------------------------------------
    -- Assemble the final API-style JSON envelope.
    -- statusCode 200 here reflects "data assembled successfully"; a caller
    -- wrapping this in TRY/CATCH (see usp_GetPayoRewardMilestoneConfig
    -- below) is responsible for surfacing 500 on failure, since this
    -- construct (a scalar function) cannot trap its own errors.
    -----------------------------------------------------------------------
    SET @Result =
        N'{'
            + N'"statusCode":200,'
            + N'"status":"OK",'
            + N'"message":"Payo reward milestone configuration retrieved successfully.",'
            + N'"data":{'
                + N'"milestones":'                 + ISNULL(@MilestonesJson,                N'[]') + N','
                + N'"currencies":'                 + ISNULL(@CurrenciesJson,                N'[]') + N','
                + N'"milestoneRewardTypes":'       + ISNULL(@MilestoneRewardTypesJson,      N'[]') + N','
                + N'"slabPercentages":'            + ISNULL(@SlabPercentageJson,             N'[]') + N','
                + N'"completionBonusPercentages":' + ISNULL(@CompletionBonusPercentageJson,  N'[]') + N','
                + N'"settlementPeriodDays":'       + ISNULL(@SettlementPeriodDaysJson,       N'[]')
            + N'}'
        + N'}';

    RETURN @Result;

END;
GO
