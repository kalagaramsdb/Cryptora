/****** Object:  StoredProcedure [dbo].[usp_FetchCryptoNews]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Procedure:   dbo.usp_FetchCryptoNews
-- Purpose:     Fetches cryptocurrency-related news articles (Bitcoin, Ethereum,
--              Crypto) from the NewsAPI.org "everything" endpoint and inserts
--              new (non-duplicate) articles into dbo.Payo_News_Articles.
--              Pagination is handled via a WHILE loop, up to @MaxPages pages.
--
-- Parameters:
--   @ApiKey    - NewsAPI.org API key used to authenticate the HTTP request.
--   @MaxPages  - Maximum number of pages to fetch (default 1 -- see note below).
--   @PageSize  - Number of articles requested per page (default 100, NewsAPI's
--                max allowed page size).
--
-- Notes:
--   - Payo_News_Articles columns: Id, Title, Description, Url, Source,
--     PublishedAt, FetchedAt, UrlToImage. There are no Author/Content
--     columns, so those API fields are not persisted. FetchedAt is
--     stamped with GETDATE() at insert time.
--   - NewsAPI.org's free/Developer plan caps a query at 100 TOTAL results,
--     not 100 per page. With @PageSize = 100, page 1 already consumes the
--     entire allowance -- any @MaxPages > 1 will fail on page 2 with
--     "You have requested too many results." This is an API plan
--     limitation, not a bug here. Leave @MaxPages = 1 unless/until the
--     NewsAPI account is upgraded.
--
--   HISTORY (why this version looks the way it does):
--   - FIX (2026-07-31): a previous revision had this procedure's own
--     outer-script logic (TRUNCATE/UPDATE/SELECT) and a self-call pasted
--     into its own body, causing infinite recursion (Msg 217). That logic
--     belongs in the CALLING script (refresh_crypto_news.sql) and has
--     been removed from here.
--   - FIX (2026-08-01): a page that failed to parse was being treated the
--     same as a genuinely empty page, so the loop's BREAK fired on the
--     very first bad page regardless of @MaxPages. A dedicated
--     @PageFailed flag now distinguishes "this page errored" (skip it,
--     keep going) from "this page legitimately had zero articles" (stop
--     -- real end of results). Failed pages are logged, with the raw
--     response body, to dbo.Payo_News_FailedPages.
--   - ABANDONED APPROACH (2026-08-01): originally used sp_OACreate /
--     sp_OAMethod / sp_OAGetProperty (OLE Automation) with
--     WinHttp.WinHttpRequest.5.1 to perform the HTTP GET directly in
--     T-SQL. This turned out to be fundamentally unreliable for a
--     response of this size:
--       * Capturing responseText via 'INSERT INTO #temp EXEC
--         sp_OAGetProperty ...' silently truncated the body to ~2000
--         characters -- nowhere near a full 100-article payload -- which
--         produced malformed/incomplete JSON on every run with no error
--         raised.
--       * Switching to 'EXEC sp_OAGetProperty @Object, 'responseText',
--         @Var OUTPUT' failed outright with "Error in srv_convert"
--         (HRESULT -2147211494). sp_OAGetProperty's OUTPUT-parameter
--         marshalling predates SQL Server's MAX data types and cannot
--         reliably return a string that requires NVARCHAR(MAX) storage.
--     OLE Automation string marshalling has hard size limits that no
--     amount of T-SQL-side chunking reliably works around for a payload
--     this size. Rather than continuing to patch around it, the HTTP
--     fetch itself was moved outside SQL Server entirely.
--   - CURRENT APPROACH (2026-08-01): each page is fetched by shelling out
--     (via xp_cmdshell) to PowerShell's Invoke-WebRequest, which writes
--     the raw JSON response directly to a file on disk. The file is then
--     loaded into a variable with OPENROWSET(BULK ..., SINGLE_CLOB),
--     which has no meaningful size limit. This sidesteps OLE Automation's
--     string-marshalling limitations completely. See
--     enable_xp_cmdshell.sql for the one-time prerequisite setup
--     (enables xp_cmdshell, creates the temp folder). xp_cmdshell is a
--     powerful, security-sensitive feature -- see the notes in that
--     script before running it.
--   - Percent signs in the URL (from %20 encoding etc.) are doubled
--     (REPLACE(@Url, '%', '%%')) before being placed on the xp_cmdshell
--     command line, because cmd.exe treats a lone '%' as the start of an
--     environment-variable reference (%VAR%) and would otherwise silently
--     mangle the URL's percent-encoding.
--   - [Net.ServicePointManager]::SecurityProtocol is explicitly forced to
--     TLS 1.2 in the PowerShell command, since older Windows/.NET
--     defaults can otherwise fail TLS negotiation against APIs that no
--     longer accept older protocol versions.
--   - Per-page parsing is wrapped in TRY/CATCH: a bad/malformed page is
--     logged and skipped rather than aborting the whole run and losing
--     previously-fetched pages.
-- =============================================================================
CREATE   PROCEDURE [dbo].[usp_FetchCryptoNews]
    @ApiKey    NVARCHAR(200),      -- NewsAPI.org API key
    @MaxPages  INT = 1,            -- Max number of pages to iterate through
                                    -- (Developer/free NewsAPI plan allows only
                                    -- 100 results TOTAL per query; with
                                    -- @PageSize = 100 that's exactly 1 page)
    @PageSize  INT = 100           -- Number of articles per page (API max = 100)
AS
BEGIN
    SET NOCOUNT ON;  -- Suppress "N rows affected" messages for cleaner output

    -- -------------------------------------------------------------------
    -- Variable declarations
    -- -------------------------------------------------------------------
    DECLARE @ResponseText   NVARCHAR(MAX);     -- Raw JSON response body from the API
    DECLARE @Url            NVARCHAR(4000);    -- Fully constructed request URL for current page
    DECLARE @UrlForCmd      NVARCHAR(4000);    -- Same URL with '%' doubled, safe for cmd.exe
    DECLARE @Page           INT = 1;           -- Current page number being fetched
    DECLARE @TotalResults   INT = NULL;        -- Total number of results reported by the API (captured once)
    DECLARE @ArticlesInPage INT;               -- Number of articles returned in the current page's response
    DECLARE @StatusValue    NVARCHAR(50);      -- API "status" field ("ok" or "error")
    DECLARE @ErrorMsg       NVARCHAR(4000);    -- Captured error message for a failed page
    DECLARE @PageFailed     BIT;               -- 1 = this page threw a parse error (distinct from "0 articles")
    DECLARE @TempDir        NVARCHAR(260) = N'C:\Scripts\Temp';
    DECLARE @FilePath       NVARCHAR(300);     -- Per-page JSON file written by PowerShell
    DECLARE @Cmd            NVARCHAR(4000);    -- xp_cmdshell command string
    DECLARE @DelCmd         NVARCHAR(400);     -- Cleanup command for the temp file
    DECLARE @LoadSql        NVARCHAR(1000);    -- Dynamic SQL to load the file via OPENROWSET

    -- -------------------------------------------------------------------
    -- Main pagination loop: fetch pages until @MaxPages is reached,
    -- the API returns an application-level error, or a page legitimately
    -- returns zero articles. A page that fails to *parse* does NOT stop
    -- pagination -- it's logged and skipped instead.
    -- -------------------------------------------------------------------
    WHILE @Page <= @MaxPages
    BEGIN
        -- Build the request URL for the current page.
        SET @Url =
            'https://newsapi.org/v2/everything?q=bitcoin%20OR%20ethereum%20OR%20crypto'
            + '&sortBy=publishedAt'
            + '&pageSize=' + CAST(@PageSize AS NVARCHAR(10))
            + '&page='     + CAST(@Page AS NVARCHAR(10))
            + '&apiKey='   + @ApiKey;

        -- cmd.exe treats a lone '%' as the start of an environment
        -- variable reference (%VAR%). Double every '%' so the literal
        -- percent-encoding in the URL (%20 etc.) survives intact once it
        -- reaches PowerShell.
        SET @UrlForCmd = REPLACE(@Url, '%', '%%');

        SET @FilePath = @TempDir + N'\newsapi_page' + CAST(@Page AS NVARCHAR(10)) + N'.json';

        SET @Cmd =
            N'powershell -NoProfile -NonInteractive -Command "' +
            N'[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; ' +
            N'Invoke-WebRequest -Uri ''' + @UrlForCmd + N''' -UseBasicParsing -OutFile ''' + @FilePath + N'''"';

        -- Reset per-page state.
        SET @ArticlesInPage = 0;
        SET @StatusValue    = NULL;
        SET @PageFailed     = 0;
        SET @ResponseText   = NULL;

        BEGIN TRY
            -- ------------------------------------------------------------
            -- Fetch the page: PowerShell writes the raw JSON straight to
            -- disk, entirely outside of SQL Server's OLE Automation
            -- string marshalling.
            -- ------------------------------------------------------------
            EXEC master..xp_cmdshell @Cmd, NO_OUTPUT;

            -- ------------------------------------------------------------
            -- Load the file's full contents into @ResponseText. OPENROWSET
            -- doesn't accept a variable for the file path directly, so
            -- this goes through dynamic SQL.
            -- ------------------------------------------------------------
            SET @LoadSql = N'SELECT @OutResp = BulkColumn FROM OPENROWSET(BULK ''' + @FilePath + N''', SINGLE_CLOB) AS x';
            EXEC sp_executesql @LoadSql, N'@OutResp NVARCHAR(MAX) OUTPUT', @OutResp = @ResponseText OUTPUT;

            IF @ResponseText IS NULL OR LEN(@ResponseText) = 0
                RAISERROR('Response file was empty or could not be read: %s', 16, 1, @FilePath);

            -- Pull top-level status / totalResults fields.
            SELECT
                @StatusValue  = JSON_VALUE(@ResponseText, '$.status'),
                @TotalResults = ISNULL(@TotalResults, TRY_CAST(JSON_VALUE(@ResponseText, '$.totalResults') AS INT));

            IF @StatusValue <> 'ok'
            BEGIN
                DECLARE @ApiErrorMsg NVARCHAR(4000) = JSON_VALUE(@ResponseText, '$.message');
                PRINT 'API returned an error on page ' + CAST(@Page AS NVARCHAR(10))
                      + ': ' + ISNULL(@ApiErrorMsg, '(no message)');
                BREAK; -- stop pagination on API-level error (this is a real stop condition, not a parse failure)
            END

            -- Insert only articles whose Url isn't already present.
            -- Note: Payo_News_Articles has no Author/Content columns, so
            -- those fields from the API response are not persisted here.
            INSERT INTO dbo.Payo_News_Articles
                (Title, Description, Url, Source, PublishedAt, FetchedAt, UrlToImage)
            SELECT
                a.Title,
                a.Description,
                a.Url,
                a.Source,
                TRY_CAST(a.PublishedAt AS DATETIME),
                GETDATE(),
                a.UrlToImage
            FROM OPENJSON(@ResponseText, '$.articles')
                WITH (
                    Source       NVARCHAR(200)  '$.source.name',
                    Title        NVARCHAR(1000) '$.title',
                    Description  NVARCHAR(MAX)  '$.description',
                    Url          NVARCHAR(1000) '$.url',
                    UrlToImage   NVARCHAR(1000) '$.urlToImage',
                    PublishedAt  NVARCHAR(50)   '$.publishedAt'
                ) AS a
            WHERE a.Url IS NOT NULL
              AND NOT EXISTS (
                SELECT 1
                FROM dbo.Payo_News_Articles existing
                WHERE existing.Url = a.Url
            );

            -- Count of articles the API returned on this page (regardless
            -- of how many were new vs. duplicates) -- used to detect
            -- end-of-results.
            SELECT @ArticlesInPage = COUNT(*)
            FROM OPENJSON(@ResponseText, '$.articles');

            PRINT 'Page ' + CAST(@Page AS NVARCHAR(10))
                  + ' - status: ' + ISNULL(@StatusValue, 'NULL')
                  + ', articles returned: ' + CAST(@ArticlesInPage AS NVARCHAR(10))
                  + ', totalResults: ' + CAST(ISNULL(@TotalResults, 0) AS NVARCHAR(10));

        END TRY
        BEGIN CATCH
            SET @ErrorMsg = ERROR_MESSAGE();
            PRINT 'ERROR parsing page ' + CAST(@Page AS NVARCHAR(10))
                  + ' at ' + CONVERT(VARCHAR, GETDATE(), 120) + ': ' + @ErrorMsg;
            PRINT 'Response length: ' + CAST(LEN(ISNULL(@ResponseText, '')) AS NVARCHAR(10));

            -- Log the raw failed response so it can be inspected offline
            -- (table is created once, outside this proc -- see
            -- create_Payo_News_FailedPages.sql). Wrapped in its own
            -- TRY/CATCH so a missing/locked log table can't itself abort
            -- the run.
            BEGIN TRY
                INSERT INTO dbo.Payo_News_FailedPages (PageNumber, ErrorMsg, RawResponse)
                VALUES (@Page, @ErrorMsg, @ResponseText);
            END TRY
            BEGIN CATCH
                PRINT 'Could not log failed page ' + CAST(@Page AS NVARCHAR(10))
                      + ' to dbo.Payo_News_FailedPages: ' + ERROR_MESSAGE();
            END CATCH;

            -- This page failed to fetch/parse -- that's different from
            -- the API legitimately having no more results. Mark it as
            -- failed so the loop below does NOT treat it as
            -- end-of-results.
            SET @PageFailed     = 1;
            SET @ArticlesInPage = 0;
        END CATCH;

        -- Clean up this page's temp file regardless of success/failure.
        SET @DelCmd = N'del /f /q "' + @FilePath + N'"';
        EXEC master..xp_cmdshell @DelCmd, NO_OUTPUT;

        -- ---------------------------------------------------------------
        -- Determine whether there are more pages to fetch.
        -- Only stop when a page comes back GENUINELY empty (0 articles,
        -- no parse error). A parse failure just skips this page and
        -- moves on to the next one.
        -- ---------------------------------------------------------------
        IF @PageFailed = 0 AND @ArticlesInPage = 0
            BREAK;

        -- Move on to the next page (always -- including after a failed page).
        SET @Page += 1;
    END

    -- Final summary output.
    PRINT 'Done. Total results available from API: ' + CAST(ISNULL(@TotalResults, 0) AS NVARCHAR(10));
END;
GO
