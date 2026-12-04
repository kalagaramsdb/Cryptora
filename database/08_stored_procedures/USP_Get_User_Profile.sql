/****** Object:  StoredProcedure [dbo].[USP_Get_User_Profile]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Procedure   : dbo.usp_GetUserProfileJSON
-- Purpose     : Validates a session token, then returns a single flat JSON
--               object containing the user's wallet balance, profile details
--               (decrypted), KYC status, and total active transaction count.
--
-- Parameters  : @session_token VARCHAR(500) - plaintext token supplied by the
--               caller (App/API layer). This is matched against the
--               *decrypted* session_token or refresh_token stored in
--               Payo_User_Sessions.
--
-- Returns     : A single row / single column JSON result:
--                 Success       -> { "Status": 200, "Data": { ...profile fields... } }
--                 Bad request   -> { "Status": 400, "Message": "..." }  (missing/empty token)
--                 Unauthorized  -> { "Status": 401, "Message": "..." }  (session invalid/expired)
--                 Forbidden     -> { "Status": 403, "Message": "..." }  (account/wallet exists but inactive)
--                 Not found     -> { "Status": 404, "Message": "..." }  (no registration/wallet record at all)
--                 Server error  -> { "Status": 500, "Message": "..." }  (unexpected/system error)
--
-- Notes       : - No explicit transaction is used because this procedure is
--                 read-only (no INSERT/UPDATE/DELETE). Wrapping read-only
--                 SELECTs in a transaction only holds locks longer with no
--                 benefit.
--               - Passphrase is centralized in @PassPhrase; update in one
--                 place only if it ever changes.
--               - "Expiers_at" is the confirmed real column name on
--                 Payo_User_Sessions (holds session expiry timestamp) -
--                 not a typo, kept as-is intentionally.
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_Get_User_Profile]
    @session_token VARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;

    -- ------------------------------------------------------------------------
    -- Local variables
    -- ------------------------------------------------------------------------
    DECLARE @UserId              BIGINT;
    DECLARE @KYC_Status          VARCHAR(20);
    DECLARE @Total_Transactions  INT;
    DECLARE @PassPhrase          VARCHAR(100) = 'Key';   -- single source of truth for decryption key
    DECLARE @ErrorMsg            VARCHAR(500) = NULL;
    DECLARE @StatusCode          INT          = NULL;

    -- Normalize input once so every subsequent comparison uses the same value
    SET @session_token = LTRIM(RTRIM(@session_token));

    -- ------------------------------------------------------------------------
    -- Step 1: Basic input validation (BEFORE hitting the database)
    -- ------------------------------------------------------------------------
    IF @session_token IS NULL OR @session_token = ''
    BEGIN
        SET @ErrorMsg   = 'Session token is required';
        SET @StatusCode = 400;  -- Bad Request: malformed/missing input, not an auth failure
    END

    -- ------------------------------------------------------------------------
    -- Step 2: Resolve the session to a user, only if input passed validation
    -- ------------------------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        SELECT TOP 1 @UserId = user_id
        FROM Payo_User_Sessions
        WHERE (
                CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @session_token
             OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, refresh_token))  = @session_token
              )
          AND is_active   = 'A'
          AND Expiers_at   > GETDATE()   -- confirmed column: holds session expiry timestamp
        ORDER BY Expiers_at DESC;        -- deterministic pick: most recently expiring / most recent session

        IF @UserId IS NULL
        BEGIN
            SET @ErrorMsg   = 'Session expired or invalid';
            SET @StatusCode = 401;  -- Unauthorized: token didn't resolve to an active session
        END
    END

    -- ------------------------------------------------------------------------
    -- Step 3: Short-circuit and return the error JSON if validation failed
    -- ------------------------------------------------------------------------
    IF @ErrorMsg IS NOT NULL
    BEGIN
        SELECT (
            SELECT @StatusCode AS Status, @ErrorMsg AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END

    -- ------------------------------------------------------------------------
    -- Step 4: Fetch profile / KYC / transaction data
    --         (No transaction wrapper needed - this is read-only.)
    -- ------------------------------------------------------------------------
    BEGIN TRY

        -- KYC status: 4 approved documents (KYC_Status_Id = 2) means complete
        SELECT @KYC_Status = CASE WHEN COUNT(*) = 4 THEN 'KYC Completed' ELSE 'KYC Pending' END
        FROM Payo_User_KYC_Documents
        WHERE UserId = @UserId
          AND KYC_Status_Id = 2;

        -- Count of active ledger transactions created by this user
        SELECT @Total_Transactions = COUNT(*)
        FROM Payo_Ledger_Transactions
        WHERE created_by = @UserId
          AND status = 'A';

        -- --------------------------------------------------------------------
        -- Step 5: Existence / status checks, so the caller can tell apart
        --         "record doesn't exist" (404) from "record exists but
        --         disabled" (403), instead of collapsing both into 404.
        -- --------------------------------------------------------------------
        DECLARE @RegExists     BIT = 0, @RegActive    BIT = 0;
        DECLARE @WalletExists  BIT = 0, @WalletActive BIT = 0;

        SELECT
            @RegExists = 1,
            @RegActive = CASE WHEN isactive = 'A' THEN 1 ELSE 0 END
        FROM Payo_Users_Registration WITH (NOLOCK)
        WHERE userid = @UserId;

        SELECT
            @WalletExists  = 1,
            @WalletActive  = CASE WHEN status = 'A' THEN 1 ELSE 0 END
        FROM Payo_Wallets WITH (NOLOCK)
        WHERE userid = @UserId;

        IF @RegExists = 0 OR @WalletExists = 0
        BEGIN
            -- No registration and/or no wallet row exists for this user at all
            SELECT (
                SELECT 401 AS Status, 'User registration or wallet record not found' AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
            RETURN;
        END

        IF @RegActive = 0 OR @WalletActive = 0
        BEGIN
            -- Record(s) exist, but the account and/or wallet is disabled/suspended
            SELECT (
                SELECT 403 AS Status, 'User account or wallet is inactive' AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
            RETURN;
        END

        -- --------------------------------------------------------------------
        -- Step 6: Build the single flat JSON payload (all checks passed)
        -- --------------------------------------------------------------------
        DECLARE @JsonResult NVARCHAR(MAX);

        SELECT @JsonResult = (
            SELECT
                CONVERT(VARCHAR(50), CAST(w.available_balance AS FLOAT))                          AS Available_Balance,
                r.referral_code                                                                    AS Referral_Code,
                r.full_name                                                                        AS Full_Name,
                CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, r.email_address))            AS Email_Address,
                r.mobile_country_code + ' - ' + CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, r.mobile)) AS Mobile_Number,
                @KYC_Status                                                                        AS KYC_Status,
                @Total_Transactions                                                                AS Total_Transactions
            FROM Payo_Users_Registration r WITH (NOLOCK)
            INNER JOIN Payo_Wallets w WITH (NOLOCK) ON r.userid = w.userid
            WHERE r.isactive = 'A'
              AND w.status   = 'A'
              AND r.userid   = @UserId
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );

        -- Step 7: Success - merge Status:200 into the payload and return it
        SELECT (
            SELECT
                200 AS Status,
                JSON_QUERY(@JsonResult) AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH
        -- Unexpected error (decryption failure, bad passphrase, etc.)
        DECLARE @CatchErrorMsg VARCHAR(500) = ERROR_MESSAGE();

        SELECT (
            SELECT 500 AS Status, @CatchErrorMsg AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END CATCH
END
GO
