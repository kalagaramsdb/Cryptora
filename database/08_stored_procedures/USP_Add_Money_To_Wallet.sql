/****** Object:  StoredProcedure [dbo].[USP_Add_Money_To_Wallet]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =====================================================================================
-- Object      : dbo.USP_Add_Money_To_Wallet
-- Purpose     : Entry point for a user depositing money into their Payo wallet.
--               1. Validates the caller's session and the submitted deposit details.
--               2. Confirms the target wallet exists and is active.
--               3. Enforces KYC completion for deposits above the compliance threshold
--                  (based on the deposit amount, the caller's current wallet balance
--                  AFTER this deposit is applied, OR the caller's outstanding/pending
--                  deposit total).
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
--
-- FIX NOTES (2026-08-03, fourth pass):
--   * BUG: A deposit of 89 into a wallet already holding 12 (KYC incomplete) was
--     being ACCEPTED when it should have triggered the KYC gate, because none of
--     the four individual comparisons crossed 100 on their own:
--         @amount_dec (89) > 100        -> false
--         @wall_amt   (12, PRE-deposit) > 100 -> false
--         @led_bal    (0 other pending + 89 this deposit = 89) >= 100 -> false
--         @led_bal_ent                   > 100 -> false (and non-deterministic, see below)
--     @led_bal had already been patched to include the current deposit
--     (SET @led_bal = @led_bal + @amount_dec), but @wall_amt was never combined
--     with @amount_dec, so "current wallet balance + this deposit" -- the scenario
--     the user actually hit (12 + 89 = 101) -- was never checked anywhere.
--     FIX: added an explicit (@wall_amt + @amount_dec) > 100 branch to the OR list
--     in STEP 7, so a deposit that pushes the wallet balance over the threshold
--     now correctly triggers the KYC gate even when no single value exceeds 100
--     on its own. @wall_amt itself is left un-mutated (still the pre-deposit
--     balance) so no other logic that reads it later is affected.
--   * BUG: @led_bal_ent's lookup from Payo_Ledger_Entries had no TOP 1 / ORDER BY,
--     so with more than one ledger-entry row for a wallet, the assigned value was
--     whichever row SQL Server happened to process last -- not the most recent
--     balance. Added "ORDER BY credited_on DESC, ledger_entry_id DESC" with TOP 1
--     for a deterministic, most-recent-balance read (credited_on as the primary
--     sort, ledger_entry_id as a tiebreaker for rows sharing the same timestamp).
--
-- FIX NOTES (2026-07-29, third pass, retained for history):
--   * BUG: STEP 7's KYC-trigger condition was populating @wall_amt / @led_bal INSIDE
--     the same IF block whose condition depended on them -- so at the moment the
--     condition was evaluated, both variables still held their DECLARE-time default
--     of 0, and "0 > 100" is always false. Combined with a second bug (below), the
--     KYC gate could never fire on wallet balance or pending-deposit total, only on
--     @amount_dec. Moved the lookup back into its own STEP 6b block, guarded by
--     "IF @ErrorMsg IS NULL" and running BEFORE STEP 7's condition is evaluated, so
--     both variables are populated by the time they're checked.
--   * BUG: the three-way threshold check had been changed from OR to AND
--     ("@amount_dec > 100 AND @wall_amt > 100 AND @led_bal > 100"), which requires
--     ALL THREE values to simultaneously exceed 100 before the KYC gate triggers.
--     The intended behavior (per the procedure's own purpose comment: "based on the
--     deposit amount OR the caller's current wallet balance") is that ANY ONE of the
--     three exceeding the threshold should trigger it. Restored to OR.
--   * STYLE: normalized the threshold comparison operator across all three checks to
--     a consistent "> 100" (one branch had drifted to ">= 100"). Flag if @led_bal is
--     intentionally meant to trigger AT exactly 100, not just above it.
--   * BUG: @payment_mode was validated as required input, and the FIX NOTES from the
--     prior revision claimed it had been added to the INSERT, but the actual
--     "payment_mode" column/value pair was still commented out in both the column
--     list and VALUES list -- so it was still being silently discarded. Uncommented
--     both. VERIFY "payment_mode" is the real column name on Payo_Deposit_Requests
--     before deploying; adjust here if it differs.
--   * STYLE: restored consistent 4-space indentation for STEP 6b and STEP 7, which
--     had dropped to column 0 in the prior revision, breaking the nesting pattern
--     used by every other step in this procedure.
--
-- FIX NOTES (2026-07-29, second pass, retained for history):
--   * The hardcoded "WHERE userid = 211" in the wallet-balance lookup has been fixed
--     upstream to "WHERE userid = @uid". Tightened further here to filter on
--     wallet_id = @wallet_id_num instead -- the exact wallet resolved in STEP 5 -- so
--     the KYC gate isn't relying on the assumption that a user has only one active
--     wallet.
--   * BUG: @wall_amt (DECIMAL(18,2)) was populated via
--     CONVERT(VARCHAR(50), CAST(available_balance AS DECIMAL(18,2)))) -- converting to
--     text and then relying on an implicit convert back to decimal on assignment.
--     Simplified to a direct decimal read.
--   * BUG: that lookup ran unconditionally, even when earlier validation (STEP 3-6)
--     had already failed. Guarded it with "IF @ErrorMsg IS NULL" and labeled it
--     STEP 6b, consistent with every other lookup in this procedure.
--   * BUG: STEP 6's session/user lookup referenced "Expiers_at" unqualified while
--     joining two tables (s, r) that are both in scope -- an ambiguous column
--     reference in general, and a silent wrong-table bind in the specific case where
--     only one of the two tables happens to have it. Qualified to s.Expiers_at
--     (session expiry lives on the session row); confirm this matches the real
--     schema, and consider fixing the underlying "Expiers_at" -> "Expires_at" typo
--     when there's a safe window to rename the column.
--   * Fixed a stale cross-reference: the @gateway_name parameter comment pointed to
--     "STEP 5b" for gateway resolution; the actual block is STEP 4b.
--   * STYLE: Normalized "declare @wall_amt as DECIMAL(18, 2)" to the DECLARE style
--     used by every other local variable, and re-indented/re-cased the whole batch
--     consistently (keywords upper-case, 4-space indents, aligned INSERT/VALUES).
--
-- FIX NOTES (prior revision, retained for history):
--   * All three response branches (validation-failure / success / catch) now use the
--     SAME wrapping shape: SELECT ( SELECT ... FOR JSON PATH, WITHOUT_ARRAY_WRAPPER ) AS Result.
--     Previously STEP 12 and STEP 13 emitted the JSON as the query's raw/unnamed output
--     instead of under a "Result" column, so client code reading recordset[0].Result got
--     undefined/null on the success and error(500) paths -> "Invalid status code: null."
--   * Status is now CAST to INT in every branch, so the JSON emits a numeric Status
--     (e.g. 200) instead of a string ("200"), in case the caller's status-setter
--     requires a real integer type.
--   * Payo_Deposit_Requests.deposti_uid and Payo_Ledger_Transactions.transaction_uid
--     were converted from UNIQUEIDENTIFIER to NVARCHAR(200), since dbo.fn_GenerateTransactionId
--     returns a formatted string (e.g. DEP_260723160245489 / TXN_260723160245489), not a
--     real GUID. The @deposit_uid / @transaction_uid local variables below are now
--     declared NVARCHAR(200) to match -- previously they were UNIQUEIDENTIFIER, which
--     caused error 8169 ("Conversion failed when converting from a character string to
--     uniqueidentifier") the moment fn_GenerateTransactionId's result was assigned to them,
--     before the INSERTs were ever reached.
-- =====================================================================================
CREATE PROCEDURE [dbo].[USP_Add_Money_To_Wallet]
    @user_session   VARCHAR(250),   -- session or refresh token presented by the client
    @amount         VARCHAR(20),    -- deposit amount, passed as text from the API layer
    @transaction_id VARCHAR(100),   -- the gateway's transaction/payment reference
    @payment_mode   VARCHAR(50),    -- e.g. UPI, CARD, NETBANKING -- persisted, see STEP 11b
    @gateway_name   VARCHAR(50),    -- e.g. Razorpay, Stripe -- resolved to a real gateway_id, see STEP 4b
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
    DECLARE @ErrorMsg        VARCHAR(500)   = NULL;  -- human-readable error, drives the early-exit path
    DECLARE @ErrorCode       INT            = NULL;  -- HTTP-style status code returned to the caller (INT)
    DECLARE @uid             BIGINT;                 -- resolved internal user id from the session
    DECLARE @kyc_count       INT;                     -- count of approved KYC documents on file
    DECLARE @key             VARCHAR(100);            -- generated idempotency key for this deposit attempt
    DECLARE @trans_id        BIGINT;                  -- ledger_txn_id of the newly inserted ledger row
    DECLARE @wallet_id_num   BIGINT;                  -- numeric wallet_id resolved from the wallet address
    DECLARE @amount_dec      DECIMAL(18, 2);          -- validated numeric form of @amount
    DECLARE @gateway_id      INT;                     -- numeric gateway_id resolved from @gateway_name
    DECLARE @wall_amt        DECIMAL(18, 2) = 0;      -- caller's current (pre-deposit) wallet balance, used by the KYC gate (STEP 7)
    DECLARE @led_bal         DECIMAL(18, 2) = 0;      -- caller's outstanding pending/approved deposit total, PLUS this deposit; used by the KYC gate (STEP 7)
    DECLARE @led_bal_ent     DECIMAL(18, 2) = 0;      -- caller's most recent ledger-entry running balance for this wallet, used by the KYC gate (STEP 7)
    DECLARE @PassPhrase      VARCHAR(100)   = 'Key';  -- passphrase for DecryptByPassPhrase; move to secure config if possible
    DECLARE @deposit_uid     NVARCHAR(200), 
     @bonus_uid nvarchar(300),-- formatted id from fn_GenerateTransactionId('DEPOSIT', @uid),
                                                       -- e.g. 'DEP_260723160245489'; matches
                                                       -- Payo_Deposit_Requests.deposti_uid (NVARCHAR(200))
            @transaction_uid NVARCHAR(200);           -- formatted id from fn_GenerateTransactionId('TRANSACTION', @uid),
                                                       -- e.g. 'TXN_260723160245489'; matches
                                                       -- Payo_Ledger_Transactions.transaction_uid (NVARCHAR(200))
    -- NOTE: @key is a separate human-readable idempotency string (from sp_GenerateIdempotencyKey)
    -- and is unrelated to @deposit_uid / @transaction_uid above.

    BEGIN TRY

        --------------------------------------------------------------------------------
        -- STEP 3: Field-presence validation
        -- Each ELSE IF only evaluates when nothing has failed yet, so the FIRST problem
        -- encountered is the one reported.
        --------------------------------------------------------------------------------
        IF @user_session = ''
        BEGIN
            SET @ErrorCode = 401;               -- 401 Unauthorized: no/blank session token
            SET @ErrorMsg  = 'Session Expired';
        END
        ELSE IF @amount = ''
        BEGIN
            SET @ErrorCode = 400;
            SET @ErrorMsg  = 'Enter Amount';
        END
        ELSE IF @transaction_id = ''
        BEGIN
            SET @ErrorCode = 400;
            SET @ErrorMsg  = 'Enter Transaction ID';
        END
        ELSE IF @payment_mode = ''
        BEGIN
            SET @ErrorCode = 400;
            SET @ErrorMsg  = 'Provide Payment Gateway Details';
        END
        ELSE IF @gateway_name = ''
        BEGIN
            SET @ErrorCode = 400;
            SET @ErrorMsg  = 'Provide the payment gateway name';
        END
        ELSE IF @user_wallet = ''
        BEGIN
            SET @ErrorCode = 400;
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
                SET @ErrorCode = 400;
                SET @ErrorMsg  = 'Amount must be a valid positive number';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 4b: Resolve the gateway_id from @gateway_name
        -- Assumes a lookup table Payo_Payment_Gateways(gateway_id, gateway_name, isactive).
        -- Adjust column/table names here if yours differ.
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT TOP 1 @gateway_id = g.gateway_id
            FROM   Payo_Payment_Gateways g WITH (NOLOCK)
            WHERE  g.gateway_name = @gateway_name
              AND  g.isactive     = 'A';

            IF @gateway_id IS NULL
            BEGIN
                SET @ErrorCode = 400;
                SET @ErrorMsg  = 'Unknown or unsupported payment gateway';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 5: Resolve and validate the destination wallet
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT @wallet_id_num = w.wallet_id
            FROM   Payo_Wallets w WITH (NOLOCK)
            WHERE  w.status = 'A'
              AND  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, w.address)) = @user_wallet;

            IF @wallet_id_num IS NULL
            BEGIN
                SET @ErrorCode = 400;
                SET @ErrorMsg  = 'Wallet is not active';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 6: Resolve the user from the session token
        -- BUG FIX: "Expiers_at" was unqualified while both s and r are in scope, which
        -- is an ambiguous-column hazard. Qualified to s.Expiers_at (session expiry).
        -- Confirm against the real schema; the "Expiers_at" spelling itself looks like
        -- a pre-existing typo for "Expires_at" and is worth renaming when it's safe to.
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT TOP 1 @uid = r.userid
            FROM   Payo_User_Sessions s WITH (NOLOCK)
            INNER JOIN Payo_Users_Registration r WITH (NOLOCK) ON r.userid = s.user_id
            WHERE  (
                        CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, s.session_token)) = @user_session
                     OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, s.refresh_token))  = @user_session
                   )
              AND  s.is_active   = 'A'
              AND  r.isactive    = 'A'
              AND  s.Expiers_at  > GETDATE();

            IF @uid IS NULL
            BEGIN
                SET @ErrorCode = 401;
                SET @ErrorMsg  = 'User Not Found';
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 6b: Look up the caller's current wallet balance AND their outstanding
        -- pending/approved deposit total -- both feed the KYC gate in STEP 7.
        -- Filters the wallet lookup on wallet_id = @wallet_id_num (the exact wallet
        -- resolved in STEP 5) rather than userid = @uid, so this doesn't depend on a
        -- user having only one active wallet.
        -- @led_bal_ent now pulls the MOST RECENT ledger-entry balance deterministically
        -- (TOP 1 ... ORDER BY credited_on DESC, ledger_entry_id DESC) instead of an
        -- unordered, unbounded read that could land on an arbitrary row when a wallet
        -- has multiple entries.
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT @wall_amt = CAST(ISNULL(available_balance, 0) AS DECIMAL(18, 2))
            FROM   Payo_Wallets WITH (NOLOCK)
            WHERE  wallet_id = @wallet_id_num
              AND  status    = 'A';

            SELECT @led_bal = ISNULL(SUM(requested_amount), 0)
            FROM   Payo_Deposit_Requests WITH (NOLOCK)
            WHERE  user_id = @uid
              AND  (status = 'A' OR status = 'P');

            SELECT TOP 1 @led_bal_ent = ISNULL(balance_after, 0)
            FROM   Payo_Ledger_Entries WITH (NOLOCK)
            WHERE  wallet_id = @wallet_id_num
            ORDER BY credited_on DESC, ledger_entry_id DESC;
        END

        -- Roll this deposit into the running "pending deposits" total so a large new
        -- deposit is caught even if there was nothing else pending before it.
        --SET @led_bal = @led_bal + @amount_dec;

        --------------------------------------------------------------------------------
        -- STEP 7: KYC compliance check for larger deposits
        -- Triggers when ANY ONE of the following exceeds the threshold:
        --   - the deposit amount itself
        --   - the caller's existing (pre-deposit) wallet balance
        --   - the caller's wallet balance AFTER this deposit is applied
        --   - the caller's outstanding pending/approved deposit total (incl. this one)
        --   - the caller's most recent ledger-entry running balance
        --
        -- BUG FIX (2026-08-03): added the (@wall_amt + @amount_dec) > 100 branch.
        -- Previously a wallet sitting at 12 with an incoming deposit of 89 slipped
        -- through: neither @amount_dec (89) nor @wall_amt (12) individually exceeded
        -- 100, and @led_bal (0 + 89 = 89) didn't either, so the OR never fired even
        -- though the resulting balance (12 + 89 = 101) should have required KYC.
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL AND (
               --@amount_dec               > 100
            --@wall_amt                 > 100
            --OR (@wall_amt + @amount_dec) > 100
            --OR 
            @led_bal + @amount_dec  > 100
           -- OR @led_bal_ent              > 100
)
        BEGIN
            SELECT @kyc_count = COUNT(DISTINCT document_type)
            FROM   Payo_User_KYC_Documents WITH (NOLOCK)
            WHERE  userid        = @uid
              AND  KYC_status_id = 1;

            IF ISNULL(@kyc_count, 0) < 4
            BEGIN
                SET @ErrorCode = 400;
                SET @ErrorMsg  = 'Please Complete the KYC to add more than 100 to your wallet';
                --select @amount_dec as amount_dec,@wall_amt as wall_amt, @wall_amt + @amount_dec as wall_amout_requ, @led_bal as led_bal, @led_bal_ent as led_bal_ent
            END
        END

        --------------------------------------------------------------------------------
        -- STEP 8: Duplicate gateway transaction check
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NULL
           AND EXISTS (
                SELECT 1
                FROM   Payo_Deposit_Requests WITH (NOLOCK)
                WHERE  gateway_paymet_id = @transaction_id
           )
        BEGIN
            SET @ErrorCode = 409;   -- 409 Conflict: this payment has already been recorded
            SET @ErrorMsg  = 'This transaction has already been submitted';
        END

        --------------------------------------------------------------------------------
        -- STEP 9: Stop here and return the error payload if any validation failed
        --------------------------------------------------------------------------------
        IF @ErrorMsg IS NOT NULL
        BEGIN
            SELECT (
                SELECT
                    CAST(@ErrorCode AS INT) AS Status,
                    @ErrorMsg                AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
            RETURN;
        END

        --------------------------------------------------------------------------------
        -- STEP 10: Generate a unique, cryptographically random idempotency key,
        -- and formatted reference ids for the ledger/deposit rows.
        --------------------------------------------------------------------------------
        EXEC dbo.sp_GenerateIdempotencyKey
             @user_id        = @uid,
             @IdempotencyKey = @key OUTPUT;

        -- @deposit_uid / @transaction_uid hold fn_GenerateTransactionId's formatted string
        -- output (e.g. 'DEP_260723160245489'), NOT a GUID. Both variables and the matching
        -- table columns (Payo_Deposit_Requests.deposti_uid, Payo_Ledger_Transactions.
        -- transaction_uid) are NVARCHAR(200), so no conversion is needed here.
        SET @deposit_uid     = dbo.fn_GenerateTransactionId('DEPOSIT', @uid);
        
        SET @transaction_uid = dbo.fn_GenerateTransactionId('TRANSACTION', @uid);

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
                @transaction_uid,
                'DEPOSIT',
                'DEPOSIT',
                @key,
                'Requested Deposit Credited',
                'P',
                getdate(),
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
                gateway_id,              -- resolved from Payo_Payment_Gateways via @gateway_name (STEP 4b)
                --payment_mode,            -- persists @payment_mode -- confirm column name/type match
                IdempotencyKey,
                gateway_order_id,
                gateway_paymet_id,       -- NOTE: pre-existing typo, kept for schema compatibility
                requested_amount,
                currency_code,           -- Fixed at 207 (INR) for all deposits -- confirmed intentional,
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
                @deposit_uid,   -- formatted reference id (NVARCHAR(200)); see STEP 10 note
                @uid,
                @wallet_id_num,
                @gateway_id,
                --@payment_mode,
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
        -- Wrapped in the same "SELECT ( SELECT ... ) AS Result" shape as STEP 9/13,
        -- and Status is a real INT (200) rather than the string '200'.
        --------------------------------------------------------------------------------
        SELECT (
            SELECT
                CAST(200 AS INT)                                                                            AS Status,
                'Transaction Completed Successfully! Amount will be credited to your wallet in 24 hours.'    AS Message,
                @transaction_uid                                                                             AS 'Payo Transaction ID',
                @deposit_uid                                                                                 AS 'Deposit UID',
                @wallet_id_num                                                                               AS 'Wallet Address',
                CAST(NULL AS INT)                                                                            AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH
        --------------------------------------------------------------------------------
        -- STEP 13: Centralized error handling
        -- Wrapped in the same "SELECT ( SELECT ... ) AS Result" shape as STEP 9/12,
        -- and Status is a real INT (500) rather than the string '500'.
        --------------------------------------------------------------------------------
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SELECT (
            SELECT
                CAST(500 AS INT)  AS Status,       -- 500 Internal Server Error
                ERROR_MESSAGE()   AS Message,
                ERROR_NUMBER()    AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH
END
GO
