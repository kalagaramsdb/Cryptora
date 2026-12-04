/****** Object:  UserDefinedFunction [dbo].[fn_Get_Payo_Bonus_Schemes_JSON]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE FUNCTION [dbo].[fn_Get_Payo_Bonus_Schemes_JSON]
(
    @scheme_name VARCHAR(200) = NULL,  -- Optional filter: exact scheme name
    @scheme_code VARCHAR(100) = NULL   -- Optional filter: exact scheme code
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    /*===========================================================================
        FUNCTION : dbo.fn_Get_Payo_Bonus_Schemes_JSON
        PURPOSE  : Returns bonus scheme summary + details as JSON:
                       {
                         "Total_Schemes": <int>,       -- all schemes matching the filter (any status)
                         "Active_Schemes": <int>,      -- of those, is_active = 'A'
                         "Expired_Schemes": <int>,     -- of those, is_active = 'N' (Inactive)
                         "Total_Redemptions": <int>,   -- sum of ACTUAL redemptions for MATCHED schemes
                         "data": [ {...}, {...} ]      -- ALL matched scheme rows (any status)
                       }

        FILTER RULES:
          - If BOTH @scheme_name and @scheme_code are NULL/blank
                => match ALL schemes (no name/code restriction)
          - If either parameter is supplied
                => match schemes where scheme_name OR scheme_code equals the
                   supplied value (change OR to AND below if both must match
                   together)
          - NOTE: this filter defines which rows count toward
                  Total_Schemes / Active_Schemes / Expired_Schemes /
                  Total_Redemptions, and which rows appear in "data".

        SCHEME STATUS RULE (CHANGED):
          - Scheme_Status is now derived DIRECTLY from is_active:
                is_active = 'A'  -> "Active"
                is_active = 'N'  -> "Inactive"
                anything else    -> "Unknown" (defensive fallback; should not
                                     occur if is_active is properly constrained)
          - This is intentionally decoupled from valid_to. A scheme can be
            is_active = 'A' but have an expired valid_to date - it is still
            reported as "Active" here. The separate Is_Currently_Valid /
            Date_Range_Status fields (see below) are what surface the date
            dimension, so nothing is lost - it's just no longer conflated
            with the on/off flag.
          - Active_Schemes / Expired_Schemes counts (previously named for a
            date-based expiry concept) now simply count is_active = 'A' vs
            is_active = 'N' respectively, to stay consistent with the field
            names already in the JSON contract.

        DATA ARRAY RULE (CHANGED):
          - "data" now returns EVERY row matched by the name/code filter,
            regardless of is_active or date validity. Previously it was
            restricted to rows that were both is_active = 'A' AND within
            their valid_to window.

        DATE-VALIDITY FIELDS (still computed, no longer used to filter "data"):
          - Is_Currently_Valid = 1 when is_active = 'A' AND (valid_to IS
            NULL OR valid_to >= @CurrentDate); 0 otherwise. Kept purely as
            an informational flag per row.
          - @CurrentDate is captured ONCE at the top of the function so
            this flag is computed consistently across all rows in a single
            call.

        DATE FORMATTING & VALIDATION RULES (Valid_From / Valid_To):
          - If valid_to   IS NULL -> output "Expiry date is not provided"
                                      (an open-ended / no-expiry scheme)
          - If valid_from IS NULL -> output "Start date is not provided"
          - If a date IS present  -> formatted as 'yyyy-MM-dd HH:mm:ss'
                                      (ISO-8601-style, style 120) for a
                                      consistent, unambiguous datetime string
          - Date_Range_Status flags data-integrity problems:
                'Valid'            - both dates present and valid_from <= valid_to,
                                     OR either/both dates are open-ended (NULL)
                'Invalid: Start date after expiry date'
                                   - both dates present but valid_from > valid_to
                                     (should never happen; surfaced for visibility
                                     rather than silently hidden)

        REDEMPTION CAP RULES (Max_Redemptions_Per_User / Max_Total_Redemptions_Allowed):
          - 0    -> "Unlimited"      (business rule: 0 means no cap configured)
          - NULL -> "Not specified"  (cap was never configured for this scheme)
          - else -> the numeric value, rendered as text for a consistent
                     mixed string/number output type
          - This rule applies IDENTICALLY to both the per-user cap and the
            total cap.

        ALIAS SPELLING / NAMING FIXES:
          - Source column [schema_type] is a pre-existing typo in the base
            table (should logically be "scheme_type"). Physical column name
            left untouched (renaming a live column is a schema change, out
            of scope here); output alias corrected to "Scheme_Type".
          - "max_red_per_user" -> "Max_Redemptions_Per_User"
          - "max_red_tot"      -> "Max_Total_Redemptions_Allowed"
                (disambiguated from "Total_Redemptions", which tracks
                ACTUAL usage, not the allowed cap.)
          - All output aliases consistently use Pascal_Case throughout.

        NOTES:
          - WITH (NOLOCK) allows dirty reads for performance; acceptable
            here since this is a read-only lookup, but be aware it can
            return uncommitted data from concurrent transactions.
          - Scalar UDFs execute row-by-row and can hurt performance under
            heavy load. Prefer converting this to a stored procedure if it
            will be called frequently or from a set-based query.
    ===========================================================================*/

    DECLARE @result            NVARCHAR(MAX);
    DECLARE @total_schemes     INT;
    DECLARE @active_schemes    INT;
    DECLARE @expired_schemes   INT;
    DECLARE @total_redemptions INT;
    DECLARE @CurrentDate       DATETIME = GETDATE();  -- captured once for consistent evaluation

    -- -----------------------------------------------------------------------
    -- STEP 1: Normalize input parameters.
    --         Treat empty string / whitespace-only input the same as NULL,
    --         so callers can pass '' or ' ' and still get "no filter".
    -- -----------------------------------------------------------------------
    SET @scheme_name = NULLIF(LTRIM(RTRIM(@scheme_name)), '');
    SET @scheme_code = NULLIF(LTRIM(RTRIM(@scheme_code)), '');

    -- -----------------------------------------------------------------------
    -- STEP 2: Fetch ALL schemes matching the name/code filter ONCE,
    --         regardless of status. This is the single canonical source
    --         that every downstream figure (counts, redemption sum, and
    --         the data array) is derived from.
    -- -----------------------------------------------------------------------
    DECLARE @MatchedSchemes TABLE
    (
        Scheme_Id                 INT,
        Scheme_Name                VARCHAR(200),
        Scheme_Code                 VARCHAR(100),
        Description                  VARCHAR(500),
        Scheme_Type                  VARCHAR(100),  -- corrected alias (source column: schema_type)
        Bonus_Type                   VARCHAR(50),
        Bonus_Value                  DECIMAL(18, 2),
        Trigger_Event                 VARCHAR(100),
        Total_Redemptions_So_Far      INT,
        Scheme_Status                 VARCHAR(20),   -- 'Active' / 'Inactive' / 'Unknown', from is_active directly
        Is_Currently_Valid             BIT,           -- informational: 1 = active & within valid_to window
        Valid_From_Raw                  DATETIME,     -- internal only; not exposed in output
        Valid_To_Raw                     DATETIME,    -- internal only; not exposed in output
        Valid_From                        VARCHAR(50), -- formatted display string / status message
        Valid_To                           VARCHAR(50),-- formatted display string / status message
        Date_Range_Status                   VARCHAR(60), -- validates valid_from <= valid_to
        Max_Redemptions_Per_User             VARCHAR(20), -- 0 -> 'Unlimited', NULL -> 'Not specified', else number
        Max_Total_Redemptions_Allowed          VARCHAR(20)  -- 0 -> 'Unlimited', NULL -> 'Not specified', else number
    );

    INSERT INTO @MatchedSchemes
    (
        Scheme_Id, Scheme_Name, Scheme_Code, Description,
        Scheme_Type, Bonus_Type, Bonus_Value, Trigger_Event,
        Total_Redemptions_So_Far, Scheme_Status, Is_Currently_Valid,
        Valid_From_Raw, Valid_To_Raw, Valid_From, Valid_To, Date_Range_Status,
        Max_Redemptions_Per_User, Max_Total_Redemptions_Allowed
    )
    SELECT
        scheme_id,
        scheme_name,
        scheme_code,
        description,
        schema_type,  -- source column name unchanged; aliased above to Scheme_Type on insert
        bonus_type,
        -- Pick percentage or flat amount depending on bonus_type
        CASE WHEN bonus_type = 'PERCENTAGE' THEN bonus_percentage ELSE bonus_amount END,
        trigger_event,
        ISNULL(total_redemptions_so_far, 0),
        -- Scheme_Status: derived directly from is_active (CHANGED - no longer tied to valid_to)
        CASE
            WHEN is_active = 'A' THEN 'Active'
            WHEN is_active = 'N' THEN 'Inactive'
            ELSE 'Unknown'
        END,
        -- Is_Currently_Valid: still computed for informational purposes
        CASE
            WHEN is_active = 'A' AND (valid_to IS NULL OR valid_to >= @CurrentDate) THEN 1
            ELSE 0
        END,
        valid_from,  -- Valid_From_Raw (internal)
        valid_to,    -- Valid_To_Raw   (internal)
        -- Valid_From display: message if missing, else formatted datetime
        CASE
            WHEN valid_from IS NULL THEN 'Start date is not provided'
            ELSE CONVERT(VARCHAR(50), valid_from, 120)  -- 'yyyy-MM-dd HH:mm:ss'
        END,
        -- Valid_To display: message if missing, else formatted datetime
        CASE
            WHEN valid_to IS NULL THEN 'Expiry date is not provided'
            ELSE CONVERT(VARCHAR(50), valid_to, 120)    -- 'yyyy-MM-dd HH:mm:ss'
        END,
        -- Date_Range_Status: flag invalid ranges where start is after expiry
        CASE
            WHEN valid_from IS NOT NULL AND valid_to IS NOT NULL AND valid_from > valid_to
                THEN 'Invalid: Start date after expiry date'
            ELSE 'Valid'
        END,
        -- Max_Redemptions_Per_User: 0 -> Unlimited, NULL -> Not specified, else the number
        CASE
            WHEN max_redemptions_per_user IS NULL THEN 'Not specified'
            WHEN max_redemptions_per_user = 0     THEN 'Unlimited'
            ELSE CONVERT(VARCHAR(20), max_redemptions_per_user)
        END,
        -- Max_Total_Redemptions_Allowed: 0 -> Unlimited, NULL -> Not specified, else the number
        CASE
            WHEN max_total_redemptions IS NULL THEN 'Not specified'
            WHEN max_total_redemptions = 0     THEN 'Unlimited'
            ELSE CONVERT(VARCHAR(20), max_total_redemptions)
        END
    FROM Payo_Bonus_Schemes WITH (NOLOCK)
    WHERE
        (
            -- Case 1: no filters supplied at all -> match everything
            (@scheme_name IS NULL AND @scheme_code IS NULL)
            -- Case 2: match on name if supplied
            OR (@scheme_name IS NOT NULL AND scheme_name = @scheme_name)
            -- Case 3: match on code if supplied
            OR (@scheme_code IS NOT NULL AND scheme_code = @scheme_code)
        );

    -- -----------------------------------------------------------------------
    -- STEP 3: Derive ALL summary figures from @MatchedSchemes only.
    --         No further queries against the base table.
    -- -----------------------------------------------------------------------
    SELECT @total_schemes     = COUNT(*)                                 FROM @MatchedSchemes;
    SELECT @active_schemes    = COUNT(*)                                 FROM @MatchedSchemes WHERE Scheme_Status = 'Active';
    SELECT @expired_schemes   = COUNT(*)                                 FROM @MatchedSchemes WHERE Scheme_Status = 'Inactive';
    SELECT @total_redemptions = ISNULL(SUM(Total_Redemptions_So_Far), 0) FROM @MatchedSchemes;

    -- -----------------------------------------------------------------------
    -- STEP 4: Build the final JSON payload.
    --         "data" now contains ALL matched schemes, regardless of
    --         status (CHANGED). Only the FORMATTED Valid_From / Valid_To
    --         display columns are projected — the raw datetime columns
    --         (Valid_From_Raw / Valid_To_Raw) are internal-only and
    --         intentionally excluded from output.
    --         ISNULL(...,'[]') guarantees "data" is always an array,
    --         even when zero rows matched.
    -- -----------------------------------------------------------------------
    SELECT @result = (
        SELECT
            @total_schemes     AS Total_Schemes,
            @active_schemes    AS Active_Schemes,
            @expired_schemes   AS Expired_Schemes,
            @total_redemptions AS Total_Redemptions,
            JSON_QUERY(
                ISNULL(
                    (
                        SELECT
                            Scheme_Id,
                            Scheme_Name,
                            Scheme_Code,
                            Description,
                            Scheme_Type,
                            Bonus_Type,
                            Bonus_Value,
                            Trigger_Event,
                            Scheme_Status,
                            Is_Currently_Valid,
                            Valid_From,
                            Valid_To,
                            Date_Range_Status,
                            Max_Redemptions_Per_User,
                            Max_Total_Redemptions_Allowed,
                            Total_Redemptions_So_Far
                        FROM @MatchedSchemes
                        FOR JSON PATH
                    ),
                    '[]'
                )
            ) AS data
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    -- Final safety net: never return NULL from this function
    RETURN ISNULL(@result, '{"Total_Schemes":0,"Active_Schemes":0,"Expired_Schemes":0,"Total_Redemptions":0,"data":[]}');
END;
GO
