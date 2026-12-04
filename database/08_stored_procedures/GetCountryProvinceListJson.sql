/****** Object:  StoredProcedure [dbo].[GetCountryProvinceListJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================
-- Procedure: GetCountryProvinceListJson
-- Purpose  : Returns active countries along with their active
--            provinces as a normalized JSON structure - each
--            country appears once, with its provinces nested as
--            a child array, instead of the country's fields being
--            repeated once per province row.
-- Params   : none
-- Output   : JSON array of countries, each with a nested
--            "provinces" array, e.g.:
--            [
--              {
--                "country_code": 1,
--                "country_calling_code": "91",
--                "country_name": "India",
--                "country_short_code": "IN",
--                "provinces": [
--                  { "province_id": 1, "province_name": "Andhra Pradesh" },
--                  { "province_id": 2, "province_name": "Telangana" }
--                ]
--              }
--            ]
-- =============================================
CREATE PROCEDURE [dbo].[GetCountryProvinceListJson]
AS
BEGIN
    SET NOCOUNT ON;

    -- Outer query: one row per active country
    SELECT 
        c.country_code,
        c.country_calling_code,
        c.country_name,
        c.country_short_code,

        -- Inner query: provinces for this country only, active,
        -- pulled in as a nested JSON array via correlated subquery
        (
            SELECT
                p.province_id,
                p.province_name
            FROM Payo_Province_List p WITH (NOLOCK)
            WHERE p.country_id = c.country_code
              AND p.status = 'A'
            ORDER BY p.province_name ASC
            FOR JSON PATH   -- produces the nested "provinces" array for this country
        ) AS provinces

    FROM Payo_Country_List c WITH (NOLOCK)
    WHERE c.status = 'A'
    ORDER BY c.country_code ASC
    FOR JSON PATH;   -- wraps the whole result set as a top-level JSON array
END;
GO
