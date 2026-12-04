/****** Object:  UserDefinedFunction [dbo].[UFN_Get_Wallet_Details_JSON]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =====================================================================================
-- Object      : dbo.UFN_Get_Wallet_Details_JSON
-- Purpose     : Given a user's session or refresh token, resolve the calling user and
--               return their active wallet(s) and referral details as a JSON string.
--               1. Normalizes the incoming session token.
--               2. Decrypts stored session_token / refresh_token values and matches
--                  either against the token supplied by the caller.
--               3. Joins to the user's active wallet(s) and builds payment / referral
--                  QR code links.
--               4. Returns the result set serialized as JSON (NULL if no match found).
--
-- SECURITY NOTE (encryption): @PassPhrase must match the passphrase originally used
-- with EncryptByPassPhrase() when session_token / refresh_token / wallet address were
-- written. Consider sourcing this from a secured config table instead of a hardcoded
-- literal if that becomes a concern.
--
-- Returns     : NVARCHAR(MAX) JSON array, one element per active wallet belonging to
--               the resolved user, or NULL if the token doesn't resolve to any user/
--               active wallet.
-- =====================================================================================
CREATE FUNCTION [dbo].[UFN_Get_Wallet_Details_JSON]
(
    @user_session VARCHAR(250)   -- session or refresh token presented by the client
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    ------------------------------------------------------------------------------------
    -- STEP 1: Normalize inputs
    ------------------------------------------------------------------------------------
    SET @user_session = LTRIM(RTRIM(ISNULL(@user_session, '')));

    ------------------------------------------------------------------------------------
    -- STEP 2: Working variables
    ------------------------------------------------------------------------------------
    DECLARE @PassPhrase VARCHAR(100) = 'Key';   -- must match the passphrase used with EncryptByPassPhrase()
    DECLARE @Result     NVARCHAR(MAX);           -- final JSON payload returned to the caller

    ------------------------------------------------------------------------------------
    -- STEP 3: Resolve the user from the session/refresh token and pull wallet + referral
    -- details for all of their active wallets in a single pass.
    ------------------------------------------------------------------------------------
    SELECT @Result = (
        SELECT
            CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, w.address)) AS Wallet_ID,
            w.available_balance                                                                 AS Available_Balance,
            'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=' +
                CONVERT(VARCHAR(200), DecryptByPassPhrase(@PassPhrase, w.address))               AS QR_Code_Link_Payments,
            r.referral_code                                                                       AS Referral_Code,
            'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=' + r.referral_code    AS QR_Code_Link_Referral
        FROM Payo_Users_Registration r WITH (NOLOCK)
        INNER JOIN Payo_User_Sessions s WITH (NOLOCK) ON r.userid = s.user_id
        INNER JOIN Payo_Wallets w WITH (NOLOCK)        ON r.userid = w.userid
        WHERE r.isactive = 'A'          -- registration must be active
          AND s.is_active = 'A'         -- session/refresh token must still be active
          AND w.status = 'A'            -- wallet must be active
          AND (
                   CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, s.session_token)) = @user_session
                OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, s.refresh_token))  = @user_session
              )
        FOR JSON PATH
    );

    ------------------------------------------------------------------------------------
    -- STEP 4: Return the JSON result (NULL if the token didn't resolve to any row)
    ------------------------------------------------------------------------------------
    RETURN @Result;
END
GO
