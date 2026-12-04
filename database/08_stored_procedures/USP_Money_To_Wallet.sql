/****** Object:  StoredProcedure [dbo].[USP_Money_To_Wallet]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =====================================================================================
-- Object      : dbo.USP_Add_Money_To_Wallet
-- Purpose     : Entry point for a user depositing money into their Payo wallet.
--               1. Validates the caller's session and the submitted deposit details.
--               2. Confirms the target wallet exists and is active.
--               3. Enforces KYC completion for deposits above the compliance threshold.
--               4. Generates a unique idempotency key so retried requests don't
--                  create duplicate ledger entries / deposit records.
--               5. Writes a ledger transaction row and a deposit request row inside
--                  a single atomic transaction.
--               6. Returns a JSON payload with an HTTP-style status code.
--
-- SECURITY NOTE (encryption): decryption of wallet addresses and session tokens uses
-- DecryptByPassPhrase. @PassPhrase below must match the passphrase originally used
-- with EncryptByPassPhrase() when these columns were written. Consider sourcing this
-- from a secured config table rather than a hardcoded literal.
-- =====================================================================================
CREATE   PROCEDURE [dbo].[USP_Money_To_Wallet]
    @user_session   VARCHAR(250),   -- session or refresh token presented by the client
    @amount         VARCHAR(20),    -- deposit amount, passed as text from the API layer
    @transaction_id VARCHAR(100),   -- the gateway's transaction/payment reference
    @payment_mode   VARCHAR(50),    -- e.g. UPI, CARD, NETBANKING (currently accepted but not persisted — see bug notes)
    @gateway_name   VARCHAR(50),    -- e.g. Razorpay, Stripe — now resolved to a real gateway_id, see STEP 5b
    @user_wallet    VARCHAR(50)     -- the destination wallet address, decrypted/plain text as sent by client
AS
BEGIN
    SET NOCOUNT ON;      -- stop row-count messages from interfering with the JSON result set
    SET XACT_ABORT ON;   -- guarantees SQL Server auto-rolls-back the transaction on any runtime error,
                          -- so a failure mid-INSERT can never leave a half-written ledger/deposit pair

    ------------------------------------------------------------------------------------
    -- STEP 1: Normalize inputs
    ------------------------------------------------------------------------------------
    SET @user_session   = LTRIM(RTRIM(ISNULL(@user_session, '')));
    SET @amount         = LTRIM(RTRIM(ISNULL(@amount, '')));
    SET @transaction_id = LTRIM(RTRIM(ISNULL(@transaction_id, '')));
    SET @payment_mode   = LTRIM(RTRIM(ISNULL(@payment_mode, '')));
    SET @gateway_name   = LTRIM(RTRIM(ISNULL(@gateway_name, '')));
    SET @user_wallet    = LTRIM(RTRIM(ISNULL(@user_wallet, '')));

    ------------------------------------------------------------------------------------
    -- STEP 2: Working variables
    ------------------------------------------------------------------------------------
    DECLARE @ErrorMsg      VARCHAR(500)     = NULL;   -- human-readable error, drives the early-exit path
    DECLARE @ErrorCode     VARCHAR(3)       = NULL;   -- HTTP-style status code returned to the caller
    DECLARE @uid           BIGINT;                     -- resolved internal user id from the session
    DECLARE @kyc_count     INT;                        -- count of approved KYC documents on file
    DECLARE @key           VARCHAR(100);                -- generated idempotency key for this deposit attempt
    DECLARE @trans_id      BIGINT;                      -- ledger_txn_id of the newly inserted ledger row
    DECLARE @wallet_id_num BIGINT;                       -- numeric wallet_id resolved from the wallet address
    DECLARE @amount_dec    DECIMAL(18, 2);                -- validated numeric form of @amount
    DECLARE @gateway_id    INT;                            -- numeric gateway_id resolved from @gateway_name
    DECLARE @PassPhrase    VARCHAR(100) = 'Key';            -- passphrase for DecryptByPassPhrase; move to secure config if possible

    BEGIN TRY

        --------------------------------------------------------------------------------
        -- STEP 3: Field-presence validation
        -- Each ELSE IF only evaluates when nothing has failed yet, so the FIRST problem
        -- encountered is the one reported.
        --------------------------------------------------------------------------------
        IF @user_session = ''
        BEGIN
            SET @ErrorCode = '401';               -- 401 Unauthorized: no/blank session token
            SET @ErrorMsg  = 'Session Expired';
        END
        ELSE IF @amount = ''
        BEGIN
            SET @ErrorCode = '400';
            SET @ErrorMsg  = 'Enter Amount';
        END
        ELSE IF @transaction_id = ''
        BEGIN
            SET @ErrorCode = '400';
            SET @ErrorMsg  = 'Enter Transaction ID';
        END
        ELSE IF @payment_mode = ''
        BEGIN
            SET @ErrorCode = '400';
            SET @ErrorMsg  = 'Provide Payment Gateway Details';
        END
        ELSE IF @gateway_name = ''
        BEGIN
            SET @ErrorCode = '400';
            SET @ErrorMsg  = 'Provide the payment gateway name';
        END
        ELSE IF @user_wallet = ''
        BEGIN
            SET @ErrorCode = '400';
            SET @ErrorMsg  = 'Provide the wallet address';
        END

        --------------------------------------------------------------------------------
        -- STEP 4: Numeric validation of @amount
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SET @amount_dec = TRY_CAST(@amount AS DECIMAL(18, 2));

            IF @amount_dec IS NULL OR @amount_dec <= 0
            BEGIN
                SET @ErrorCode = '400';
                SET @ErrorMsg  = 'Amount must be a valid positive number';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 4b: Resolve the gateway_id from @gateway_name
        -- Assumes a lookup table Payo_Gateways(gateway_id, gateway_name[, is_active]).
        -- Adjust column/table names here if yours differ.
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT TOP 1 @gateway_id = g.gateway_id
            FROM Payo_Gateways g WITH (NOLOCK)
            WHERE g.gateway_name = @gateway_name;
            -- AND g.is_active = 'A'   -- uncomment if the table has an active/status flag

            IF @gateway_id IS NULL
            BEGIN
                SET @ErrorCode = '400';
                SET @ErrorMsg  = 'Unknown or unsupported payment gateway';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 5: Resolve and validate the destination wallet
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT TOP 1 @wallet_id_num = w.wallet_id
            FROM Payo_Wallets w WITH (NOLOCK)
            WHERE w.status = 'A'
              AND CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, w.address)) = @user_wallet;

            IF @wallet_id_num IS NULL
            BEGIN
                SET @ErrorCode = '400';
                SET @ErrorMsg  = 'Wallet is not active';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 6: Resolve the user from the session token
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT TOP 1 @uid = r.userid
            FROM Payo_User_Sessions s WITH (NOLOCK)
            INNER JOIN Payo_Users_Registration r WITH (NOLOCK) ON r.userid = s.user_id
            WHERE (
                       CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, s.session_token)) = @user_session
                    OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, s.refresh_token))  = @user_session
                  )
              AND s.is_active = 'A'
              AND r.isactive  = 'A';

            IF @uid IS NULL
            BEGIN
                SET @ErrorCode = '400';
                SET @ErrorMsg  = 'User Not Found';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 7: KYC compliance check for larger deposits
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL AND @amount_dec > 100
        BEGIN
            SELECT @kyc_count = COUNT(DISTINCT document_type)
            FROM Payo_User_KYC_Documents WITH (NOLOCK)
            WHERE userid = @uid
              AND KYC_status_id = 1;

            IF ISNULL(@kyc_count, 0) < 4
            BEGIN
                SET @ErrorCode = '400';
                SET @ErrorMsg  = 'Please Complete the KYC';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 8: Duplicate gateway transaction check
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
           AND EXISTS (
                SELECT 1
                FROM Payo_Deposit_Requests WITH (NOLOCK)
                WHERE gateway_paymet_id = @transaction_id
           )
        BEGIN
            SET @ErrorCode = '409';   -- 409 Conflict: this payment has already been recorded
            SET @ErrorMsg  = 'This transaction has already been submitted';
        END

        --------------------------------------------------------------------------------
        -- STEP 9: Stop here and return the error payload if any validation failed
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NOT NULL
        BEGIN
            SELECT (
                SELECT @ErrorCode AS Status, @ErrorMsg AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
            RETURN;
        END

        --------------------------------------------------------------------------------
        -- STEP 10: Generate a unique, cryptographically random idempotency key
        --------------------------------------------------------------------------------
        EXEC dbo.sp_GenerateIdempotencyKey
             @user_id        = @uid,
             @IdempotencyKey = @key OUTPUT;

        --------------------------------------------------------------------------------
        -- STEP 11: Write the ledger entry and the deposit request atomically
        --------------------------------------------------------------------------------
        BEGIN TRANSACTION;

            -- 11a. Ledger entry: the authoritative record that money movement was requested.
            INSERT INTO Payo_Ledger_Transactions WITH (ROWLOCK)
            (
                transaction_uid,
                transaction_type,
                reference_type,
                reference_id,
                description,
                status,
                created_on,
                created_by
            )
            VALUES
            (
                NEWID(),
                'DEPOSIT',
                'DEPOSIT',
                @key,
                'Requested Deposit Credited',
                'P',
                SYSDATETIME(),
                @uid
            );

            SET @trans_id = SCOPE_IDENTITY();

            -- 11b. Deposit request: the operational record used to track this specific
            -- payment through to gateway confirmation / manual review / crediting.
            INSERT INTO Payo_Deposit_Requests WITH (ROWLOCK)
            (
                deposti_uid,             -- NOTE: pre-existing typo, kept for schema compatibility
                user_id,
                wallet_id,
                gateway_id,               -- resolved from Payo_Gateways via @gateway_name (STEP 4b)
                IdempotencyKey,
                gateway_order_id,
                gateway_paymet_id,        -- NOTE: pre-existing typo, kept for schema compatibility
                requested_amount,
                currency_code,             -- Fixed at 207 (INR) for all deposits — confirmed intentional,
                                            -- not a placeholder. Revisit only if Payo starts accepting
                                            -- multi-currency deposits.
                status,
                failure_reason,
                ledger_transaction_id,
                created_on,
                updated_on,
                user_transaction_id
            )
            VALUES
            (
                @key,
                @uid,
                @wallet_id_num,
                @gateway_id,
                @key,
                @transaction_id,
                @transaction_id,
                @amount_dec,
                207,
                'P',
                'N.A.',
                @trans_id,
                GETDATE(),
                GETDATE(),
                @transaction_id
            );

        COMMIT TRANSACTION;

        --------------------------------------------------------------------------------
        -- STEP 12: Success response (200 OK)
        --------------------------------------------------------------------------------
        SELECT
            '200'                                                                                     AS Status,
            'Transaction Completed Successfully! Amount will be credited to your wallet in 24 hours.'  AS Message,
            @key                                                                                       AS 'Payo Transaction ID',
            @wallet_id_num as 'Wallet Address',
            CAST(NULL AS INT)                                                                          AS ErrorNumber
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;

    END TRY
    BEGIN CATCH
        --------------------------------------------------------------------------------
        -- STEP 13: Centralized error handling
        --------------------------------------------------------------------------------
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SELECT
            '500'            AS Status,       -- 500 Internal Server Error
            ERROR_MESSAGE()  AS Message,
            ERROR_NUMBER()   AS ErrorNumber
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;

    END CATCH
END
GO
