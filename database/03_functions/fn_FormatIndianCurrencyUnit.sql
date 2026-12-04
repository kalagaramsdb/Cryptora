/****** Object:  UserDefinedFunction [dbo].[fn_FormatIndianCurrencyUnit]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =====================================================================================
-- Author:          Venkata Ramana
-- Created Date:    2026-09-08
-- Modified By:     -
-- Modified Date:   -
-- Description:     Returns partner reward milestone details (milestone achieved,
--                   partner level, business slab, slab rate, completion bonus, and
--                   reward type) from Payo_Reward_Milestones, formatted using Indian
--                   numbering units (Lakhs / Crores) and returned as a JSON document.
-- Returns:         NVARCHAR(MAX) - JSON object: { "Status", "Message", "Data" },
--                   where Data is the array of milestone reward records. Example:
--                   {
--                     "Status": "200",
--                     "Message": "Success",
--                     "Data": [
--                       {
--                         "MilestoneAchieved": "1.5 Crores",
--                         "PartnerLevel": "Gold",
--                         "BusinessSlab": "50 Lakhs - 1 Crores",
--                         "SlabRate": "5%",
--                         "CompletionBonus": "2% on first 50 Lakhs",
--                         "RewardType": "Cash Payout"
--                       }
--                     ]
--                   }
-- =====================================================================================
-- Change Log
-- -------------------------------------------------------------------------------------
-- Date          Author              Description
-- ----------    ----------------    ---------------------------------------------------
-- 2026-09-08    Venkata Ramana      Converted ad-hoc query into a reusable function.
--                                     - Fixed invalid NULL comparison ("= NULL") in
--                                       the reward-type CASE expression; replaced
--                                       with IS NULL.
--                                     - Fixed precision loss: amounts were rounded
--                                       to 0 decimal places (e.g. 1.5 Crores showed
--                                       as "2 Crores"); replaced with
--                                       FORMAT(..., '0.##'), which preserves
--                                       fractional units and trims trailing zeros.
--                                     - Extracted repeated Lakh/Crore formatting
--                                       logic into dbo.fn_FormatIndianCurrencyUnit
--                                       to remove duplication (DRY).
--                                     - Added schema prefix (dbo.) to the table
--                                       reference.
--                                     - Standardized column aliases to PascalCase
--                                       (industry-standard, no embedded spaces).
--                                     - Added an optional @PartnerLevelName filter
--                                       parameter for reusability.
--                                     - Kept WITH (NOLOCK) as in the original query;
--                                       see note in Section 2 if you want it removed.
--                                     - Corrected misspelt words in comments.
-- 2026-09-08    Venkata Ramana      Wrapped the result in a Status/Message/Data
--                                   envelope (Status "200", Message "Success").
--                                   The function previously returned only the
--                                   raw JSON array with no success indicator.
--                                   Reusing fn_BuildStatusResponseJSON wasn't
--                                   possible -- its 3rd parameter is INT, not a
--                                   data payload -- so the envelope is built
--                                   directly in this function instead.
-- =====================================================================================


-- =====================================================================================
-- SECTION 1: FORMATTING HELPER FUNCTION
-- =====================================================================================
-- Converts a raw rupee amount into the Indian Lakh/Crore display convention,
-- e.g. 15000000 -> '1.5 Crores', 250000 -> '2.5 Lakhs', 5000 -> '5000'.
-- FORMAT(..., '0.##') preserves up to two meaningful decimal places and trims
-- trailing zeros, avoiding the original bug where fractional amounts were
-- rounded away (1.5 Crores -> "2 Crores").
-- =====================================================================================

CREATE   FUNCTION [dbo].[fn_FormatIndianCurrencyUnit]
(
    @Amount DECIMAL(18,2)
)
RETURNS VARCHAR(30)
AS
BEGIN
    DECLARE @FormattedAmount VARCHAR(30);

    SET @FormattedAmount =
        CASE
            WHEN @Amount IS NULL THEN NULL
            WHEN @Amount >= 10000000
                THEN CONCAT(FORMAT(@Amount / 10000000.0, '0.##'), ' Crores')
            WHEN @Amount >= 100000
                THEN CONCAT(FORMAT(@Amount / 100000.0, '0.##'), ' Lakhs')
            ELSE CAST(@Amount AS VARCHAR(20))
        END;

    RETURN @FormattedAmount;
END;

GO
