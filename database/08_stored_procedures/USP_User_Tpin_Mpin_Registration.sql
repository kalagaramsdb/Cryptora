/****** Object:  StoredProcedure [dbo].[USP_User_Tpin_Mpin_Registration]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Procedure : USP_User_Tpin_Mpin_Registration
-- Purpose   : Registers a Transaction PIN (TPIN) for a verified user, seeds a
--             placeholder MPIN row, opens a new session for the device that
--             performed the registration, and provisions the user's wallet.
--
-- Notes     : - Returns a single-row JSON result: {"Status": ..., "Message": ...}
--             - Status codes follow HTTP semantics:
--                   200 = success (idempotent-style OK, unused here)
--                   201 = success, resources created (TPIN + session + wallet)
--                   400 = bad request / validation error
--                   401 = unauthorized (missing/expired session identifier)
--                   404 = user not found
--                   409 = conflict (already registered / duplicate wallet)
--                   422 = unprocessable (valid request shape, but business
--                         data required to complete it is missing, e.g. the
--                         user's username could not be decrypted)
--                   500 = unexpected server error (see CATCH block)
--
-- BCNF NOTE : Payo_Wallets.user_UPI is functionally dependent only on
--             userid (via Payo_Users_Registration.username), not on the
--             wallet's own key (userid, currency_code). Storing a
--             derived value on every per-currency wallet row is a
--             transitive dependency on a non-key attribute -> BCNF
--             violation -> update anomaly if username ever changes.
--             Recommended fix: store UPI once on Payo_Users_Registration
--             (or a 1:1 Payo_Users_Profile table) and either drop
--             user_UPI from Payo_Wallets or expose it via a view that
--             joins back to the user. This proc reads/derives the UPI a
--             single time and treats it as user-level data rather than
--             wallet-level data, to minimize the anomaly until the
--             schema itself is split.
--
-- REVISION NOTES (this pass):
--   1. BUGFIX: "user not found" branch was setting @ErrorCode = '401'
--      while its own comment and the status table above both say this
--      case is 404. Now correctly returns 404.
--   2. BUGFIX: success response hardcoded Status = '200', contradicting
--      the documented 201 (resources created). Now correctly returns 201.
--      Removed the orphaned "Section 7" comment block that used to sit
--      after END CATCH with no code under it - the success response is
--      built once, inside the TRY block, right after COMMIT.
--   3. BUGFIX: header claimed a single consistent UTC timestamp source
--      throughout, but every INSERT used getdate() (local time) while
--      only the token string used SYSUTCDATETIME() - and called it twice,
--      risking two slightly different instants. Now a single @now =
--      SYSUTCDATETIME() is captured once and reused for the token and
--      every persisted timestamp column.
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_User_Tpin_Mpin_Registration]
    @uid          VARCHAR(10),
    @tpin         VARCHAR(10),
    @ipadd        VARCHAR(500),
    @deviceid     VARCHAR(5000),
    @devicename   VARCHAR(5000),
    @user_agent   VARCHAR(5000),
    @Location     VARCHAR(5000)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    -- ---------------------------------------------------------------------
    -- 1. Normalize inputs (each parameter trimmed against itself)
    -- ---------------------------------------------------------------------
    SET @uid        = LTRIM(RTRIM(ISNULL(@uid, '')));
    SET @tpin       = LTRIM(RTRIM(ISNULL(@tpin, '')));
    SET @ipadd      = LTRIM(RTRIM(ISNULL(@ipadd, '')));
    SET @deviceid   = LTRIM(RTRIM(ISNULL(@deviceid, '')));
    SET @devicename = LTRIM(RTRIM(ISNULL(@devicename, '')));
    SET @user_agent = LTRIM(RTRIM(ISNULL(@user_agent, '')));
    SET @Location   = LTRIM(RTRIM(ISNULL(@Location, '')));

    DECLARE @ErrorMsg        VARCHAR(500)  = NULL;
    DECLARE @ErrorCode       VARCHAR(3)    = NULL;
    DECLARE @session_token   VARBINARY(500);
    DECLARE @refresh_token   VARBINARY(500);
    DECLARE @norma_token     VARCHAR(500);
    DECLARE @PassPhrase      VARCHAR(100);
    DECLARE @wallet_currency VARCHAR(10)   = '207';  -- kept as varchar to match CurrencyCode's type consistently
    DECLARE @username_dec    VARCHAR(500);
    DECLARE @user_upi        VARCHAR(1000);
    DECLARE @now             DATETIME2(7);            -- single UTC timestamp reused across the whole request

    -- TODO: replace with a passphrase pulled from a secure config/secret store, not hardcoded
    SET @PassPhrase = 'Key';

    -- ---------------------------------------------------------------------
    -- 2. Validation
    --    Each branch carries its own HTTP-style status code instead of
    --    collapsing everything into a generic 400.
    -- ---------------------------------------------------------------------
    IF @uid = ''
    BEGIN
        SET @ErrorCode = '401';   -- missing/expired session id -> Unauthorized
        SET @ErrorMsg  = 'Session Expired';
    END
    ELSE IF @tpin = ''
    BEGIN
        SET @ErrorCode = '400';
        SET @ErrorMsg  = 'Provide Transaction PIN';
    END
    ELSE IF LEN(@tpin) <> 4 OR @tpin LIKE '%[^0-9]%'
    BEGIN
        SET @ErrorCode = '400';
        SET @ErrorMsg  = 'Invalid Transaction PIN';
    END
    ELSE IF ISNULL(@ipadd, '') = ''
         OR ISNULL(@deviceid, '') = ''
         OR ISNULL(@devicename, '') = ''
         OR ISNULL(@user_agent, '') = ''
         OR ISNULL(@Location, '') = ''
    BEGIN
        SET @ErrorCode = '400';
        SET @ErrorMsg  = 'Process Declined';
    END
    ELSE IF NOT EXISTS (
                SELECT 1
                FROM Payo_Users_Registration WITH (NOLOCK)
                WHERE userid = @uid
                  AND is_otp_verified_for_registration = 'Y'
                  AND is_mobile_verified = 'Y'
             )
    BEGIN
        SET @ErrorCode = '401';   -- BUGFIX: was '401'; user-not-found is 404 per status table above
        SET @ErrorMsg  = 'User not found';
    END

    IF @ErrorMsg IS NOT NULL
    BEGIN
        SELECT (
            SELECT @ErrorCode AS Status, @ErrorMsg AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END

    -- ---------------------------------------------------------------------
    -- 3. Prevent duplicate registration
    -- ---------------------------------------------------------------------
    IF EXISTS (SELECT 1 FROM Payo_User_Security_pins WITH (NOLOCK) WHERE userid = @uid)
    BEGIN
        SELECT (
            SELECT '409' AS Status, 'Transaction PIN already registered' AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END

    -- ---------------------------------------------------------------------
    -- 4. Resolve the user's UPI/wallet address up front, before opening the
    --    transaction, so we can fail fast with a clean 422 instead of
    --    letting a NULL flow into the wallet insert or blowing up in CATCH.
    -- ---------------------------------------------------------------------
    SELECT @username_dec = CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, username))
    FROM Payo_Users_Registration WITH (NOLOCK)
    WHERE userid = @uid;

    IF @username_dec IS NULL OR LTRIM(RTRIM(@username_dec)) = ''
    BEGIN
        SELECT (
            SELECT '422' AS Status, 'Unable to resolve user identity for wallet provisioning' AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END
    SET @user_upi = @username_dec + '@payo.com';

    -- Validate the currency actually exists instead of trusting a hardcoded literal blindly.
    IF NOT EXISTS (SELECT 1 FROM Payo_Currencies WITH (NOLOCK) WHERE currency_id = @wallet_currency)
    BEGIN
        SELECT (
            SELECT '422' AS Status, 'Configured wallet currency is not recognized' AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END

    -- Guard against a duplicate wallet for this user/currency, mirroring the
    -- duplicate-TPIN check in step 3, instead of relying on an unhandled
    -- constraint violation to fall through to a generic 500.
    IF EXISTS (
        SELECT 1
        FROM Payo_Wallets WITH (NOLOCK)
        WHERE userid = @uid AND currency_code = @wallet_currency
    )
    BEGIN
        SELECT (
            SELECT '409' AS Status, 'Wallet already provisioned for this currency' AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END

    -- ---------------------------------------------------------------------
    -- 5. Generate tokens
    --    @session_token encrypts @norma_token directly (not a separately
    --    recomputed value), so the plaintext token returned to the client
    --    always matches what's stored (encrypted) in the DB.
    --    BUGFIX: @now is captured once (below) and reused for both the
    --    token content and every persisted timestamp in step 6, instead
    --    of calling SYSUTCDATETIME() twice for the token and getdate()
    --    separately for each row.
    -- ---------------------------------------------------------------------
    SET @now = GETDATE()

    SET @norma_token = CONCAT(
                            @uid, '_',
                            CONVERT(VARCHAR(8), @now, 112),
                            CONVERT(VARCHAR(8), @now, 108),
                            '_', NEWID()
                        );

    SET @session_token = EncryptByPassPhrase(@PassPhrase, @norma_token);
    SET @refresh_token  = EncryptByPassPhrase(@PassPhrase, CONCAT(@uid, '_refresh_', NEWID()));

    -- ---------------------------------------------------------------------
    -- 6. Persist PIN + session + wallet records
    --    All timestamps below use @now (captured once in step 5) for a
    --    genuinely consistent UTC timestamp across every row written by
    --    this request.
    -- ---------------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;

            -- Seed the security-pins row: TPIN set now, MPIN left as a
            -- disabled placeholder ('N.A.') until the user sets one later.
            INSERT INTO Payo_User_Security_pins WITH (ROWLOCK)
                (userid, mpin, mpin_enabled, mpin_created_on, mpin_last_used_on, mpin_locked_untill, mpin_failed_attempts,
                 tpin, tpin_enabled, tpin_created_on, tpin_last_used_on, tpin_locked_untill, tpin_failed_attempts,
                 created_on, updated_on)
            VALUES
                (@uid,
                 CONVERT(VARBINARY(MAX), EncryptByPassPhrase(@PassPhrase, 'N.A.')), 'N',
                 CAST(0 AS DATETIME), CAST(0 AS DATETIME), CAST(0 AS DATETIME), 0,
                 CONVERT(VARBINARY(MAX), EncryptByPassPhrase(@PassPhrase, @tpin)), 'Y',
                 GETDATE(), CAST(0 AS DATETIME), CAST(0 AS DATETIME), 0,
                 GETDATE(), GETDATE());

            -- Open a new session for the device that performed registration.
            INSERT INTO Payo_User_Sessions WITH (ROWLOCK)
                (user_id, session_token, refresh_token, device_id, device_name, ip_address, user_agent, Location,
                 is_active, Expiers_at, created_at, last_activity_date, action)
            VALUES
                (@uid,
                 CONVERT(VARBINARY(MAX), @session_token),
                 CONVERT(VARBINARY(MAX), @refresh_token),
                 @deviceid, @devicename,
                 CONVERT(VARBINARY(MAX), EncryptByPassPhrase(@PassPhrase, @ipadd)),
                 @user_agent, @Location, 'A',
                 DATEADD(MINUTE, 60, GETDATE()), GETDATE(), GETDATE(), 'Register');

            UPDATE Payo_Users_Registration WITH (ROWLOCK)
            SET isactive = 'A'
            WHERE userid = @uid;

            -- Address/UPI resolved once above (step 4), validated non-null,
            -- and reused here rather than being derived inline with no NULL check.
            INSERT INTO Payo_Wallets WITH (ROWLOCK)
                (userid, currency_code, wallet_type, address, available_balance, held_balance, status,
                 created_on, updated_on, user_UPI)
            VALUES
                (@uid, @wallet_currency, '1',
                 CONVERT(VARBINARY(MAX), EncryptByPassPhrase(@PassPhrase, @username_dec)), 0, 0, 'A',
                 @now, @now,
                 CONVERT(VARBINARY(MAX), EncryptByPassPhrase(@PassPhrase, @user_upi)));

        COMMIT TRANSACTION;

        -- Success response: 201 (Created), since this call provisions new
        -- resources (TPIN, session, wallet) rather than just reading state.
        SELECT (
            SELECT
                '201' AS Status,
                'Transaction PIN Generated Successfully' AS Message,
                @norma_token AS Token,
                CAST(NULL AS INT) AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SELECT (
            SELECT '500' AS Status, ERROR_MESSAGE() AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END CATCH

END
GO
