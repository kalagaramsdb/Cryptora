/****** Object:  StoredProcedure [dbo].[FetchAndStoreCryptoData]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================
-- Procedure   : dbo.FetchAndStoreCryptoData
-- Purpose     : Fetches live cryptocurrency market data from the
--               CoinGecko public API and refreshes it in
--               dbo.Payo_Crypto_Market_Data (latest-snapshot table,
--               not a historical log — every run replaces prior data)
-- Source API  : https://api.coingecko.com/api/v3/coins/markets
-- Notes       : Requires 'external rest endpoint enabled' = 1 (SQL Server 2025+)
-- =============================================
CREATE PROCEDURE [dbo].[FetchAndStoreCryptoData]
AS
BEGIN
    SET NOCOUNT ON;

    -- -----------------------------------------
    -- Variable declarations
    -- -----------------------------------------
    DECLARE @response  NVARCHAR(MAX);  -- Full raw response from the REST call (status, headers, body)
    DECLARE @json      NVARCHAR(MAX);  -- Just the "result" array (actual coin data) extracted from @response
    DECLARE @rowCount  INT;            -- Tracks how many rows were inserted, for logging/debugging

    BEGIN TRY

        -- -----------------------------------------
        -- STEP 1: Call the CoinGecko public API
        -- Endpoint returns top 100 coins by market cap, priced in USD
        -- NOTE: This runs BEFORE any TRUNCATE, so if the API call fails
        -- or returns bad data, the existing table data is left untouched.
        -- -----------------------------------------
        EXEC sys.sp_invoke_external_rest_endpoint
            @url      = 'https://api.coingecko.com/api/v3/coins/markets?vs_currency=usd&order=market_cap_desc&per_page=100&page=1',
            @method   = 'GET',
            @response = @response OUTPUT;

        -- -----------------------------------------
        -- STEP 2: Extract just the "result" array from the response wrapper
        -- JSON_QUERY (not JSON_VALUE) is required here because "result" is
        -- an array/object, not a scalar value.
        -- -----------------------------------------
        SET @json = JSON_QUERY(@response, '$.result');

        -- Safety check: if the API call failed or returned no data, stop here
        -- BEFORE touching the table at all — this is what prevents data loss.
        IF @json IS NULL OR ISJSON(@json) = 0
        BEGIN
            PRINT 'ERROR: No valid JSON data received from CoinGecko API. Table left unchanged.';
            PRINT CONCAT('Raw response: ', ISNULL(@response, 'NULL'));
            RETURN;
        END;

        -- -----------------------------------------
        -- STEP 3: Only now that we KNOW we have valid new data,
        -- clear the table and load the fresh snapshot.
        -- Wrapped in a transaction so TRUNCATE + INSERT succeed or fail
        -- together — never leaving the table partially/fully empty.
        -- -----------------------------------------
        BEGIN TRANSACTION;

        TRUNCATE TABLE dbo.Payo_Crypto_Market_Data;

        -- Parse the JSON array and insert each coin as a row.
        -- OPENJSON breaks the array into individual JSON objects (c.value),
        -- and JSON_VALUE extracts each specific field from that object.
        --
        -- Numeric fields use a double-cast pattern:
        --   TRY_CAST(... AS FLOAT) AS DECIMAL(...)
        -- This is necessary because some coin prices come back in
        -- scientific notation (e.g. 4.84e-06 for SHIB, PEPE, etc.),
        -- which SQL Server can only parse correctly via FLOAT first.
        --
        -- TRY_CAST (instead of CAST) ensures that if any single field on
        -- any single row is malformed, that field becomes NULL rather
        -- than failing the entire batch insert.
        INSERT INTO dbo.Payo_Crypto_Market_Data
        (
            Symbol, Name, Price, PriceChange24h, PriceChangePct24h,
            Volume24h, MarketCap, High24h, Low24h, ImageUrl, Rank, LastUpdated, Status
        )
        SELECT
            UPPER(JSON_VALUE(c.value, '$.symbol')),
            JSON_VALUE(c.value, '$.name'),
            TRY_CAST(TRY_CAST(JSON_VALUE(c.value, '$.current_price')               AS FLOAT) AS DECIMAL(20,8)),
            TRY_CAST(TRY_CAST(JSON_VALUE(c.value, '$.price_change_24h')            AS FLOAT) AS DECIMAL(20,8)),
            TRY_CAST(TRY_CAST(JSON_VALUE(c.value, '$.price_change_percentage_24h') AS FLOAT) AS DECIMAL(10,4)),
            TRY_CAST(TRY_CAST(JSON_VALUE(c.value, '$.total_volume')                AS FLOAT) AS DECIMAL(30,4)),
            TRY_CAST(TRY_CAST(JSON_VALUE(c.value, '$.market_cap')                  AS FLOAT) AS DECIMAL(30,2)),
            TRY_CAST(TRY_CAST(JSON_VALUE(c.value, '$.high_24h')                    AS FLOAT) AS DECIMAL(20,8)),
            TRY_CAST(TRY_CAST(JSON_VALUE(c.value, '$.low_24h')                     AS FLOAT) AS DECIMAL(20,8)),
            JSON_VALUE(c.value, '$.image'),
            TRY_CAST(JSON_VALUE(c.value, '$.market_cap_rank') AS INT),
            TRY_CAST(JSON_VALUE(c.value, '$.last_updated') AS DATETIME2),
            'Active'
        FROM OPENJSON(@json) AS c;

        SET @rowCount = @@ROWCOUNT;

        COMMIT TRANSACTION;

        PRINT CONCAT('SUCCESS: ', @rowCount, ' row(s) refreshed in dbo.Payo_Crypto_Market_Data.');

    END TRY
    BEGIN CATCH
        -- If anything failed after BEGIN TRANSACTION, roll back so the
        -- table isn't left truncated with no data.
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        PRINT 'ERROR occurred while fetching/refreshing crypto data. Table rolled back to prior state.';
        PRINT ERROR_MESSAGE();
    END CATCH

END;
GO
