/****** Object:  UserDefinedFunction [dbo].[fn_GetPayoNewsArticlesJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Function : dbo.fn_GetPayoNewsArticlesJson
-- Purpose  : Returns news articles from dbo.Payo_News_Articles
--            as a single JSON object containing:
--              - Date         : current date the function was executed
--              - TotalRecords : total number of articles in the table
--              - Articles     : JSON array of article records (newest first)
-- Returns  : NVARCHAR(MAX) - a JSON string
-- =============================================
CREATE FUNCTION [dbo].[fn_GetPayoNewsArticlesJson]()
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @Json NVARCHAR(MAX);

    SELECT @Json = (
        SELECT
            -- Current date only (YYYY-MM-DD), not date+time.
            -- Bracketed [Date] because DATE is a reserved keyword in SQL Server
            -- and can cause ambiguity/errors when used as a JSON key alias.
            CONVERT(VARCHAR(10), GETDATE(), 120) AS [Date],

            -- Total row count, independent of the article list below
            (SELECT COUNT(*) FROM dbo.Payo_News_Articles) AS TotalRecords,

            -- Article list as a nested JSON array.
            -- ISNULL(..., '[]') ensures we always return an empty array
            -- instead of NULL when the table has zero rows
            -- (FOR JSON PATH returns NULL, not '[]', for an empty result set).
            JSON_QUERY(ISNULL((
                SELECT
                    Title,
                    Description,
                    Url,
                    Source,
                    PublishedAt,
                    UrlToImage
                FROM dbo.Payo_News_Articles
                ORDER BY PublishedAt DESC
                FOR JSON PATH
            ), '[]')) AS Articles

        -- WITHOUT_ARRAY_WRAPPER: collapses the outer result into
        -- a single JSON object {} instead of a JSON array [{}]
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN @Json;
END
GO
