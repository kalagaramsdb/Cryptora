/****** Object:  StoredProcedure [dbo].[usp_RunCryptoMarketPipeline]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[usp_RunCryptoMarketPipeline]
    @VsCurrencyList NVARCHAR(200) = 'usd'
AS
BEGIN
    SET NOCOUNT ON;

    EXEC dbo.usp_TruncateStaging;
    EXEC dbo.usp_LoadCoinGeckoStaging @VsCurrencyList = @VsCurrencyList;
    EXEC dbo.usp_LoadBinanceIntoStaging;
    EXEC dbo.usp_LoadBinanceKlinesIntoCandles;   -- NEW: populates Payo_Crypto_Candles for GetCryptoTimeframesJson
    EXEC dbo.usp_MergeStagingToFinal;
END
GO
