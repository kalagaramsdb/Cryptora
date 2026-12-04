/****** Object:  UserDefinedFunction [dbo].[GetUserDetailsJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Function:    dbo.GetUserDetailsJson
-- Purpose:     Consolidates a user's profile, wallet, transaction summary,
--              and KYC status into a single JSON object.
-- Parameters:
--              @UserId  INT           - The ID of the user to look up.
--              @Key     NVARCHAR(MAX) - Passphrase used to decrypt encrypted
--                                       columns (mobile, email, wallet address,
--                                       UPI ID) via DecryptByPassPhrase.
-- Returns:     NVARCHAR(MAX) - A JSON string with the following structure:
--              {
--                  "Profile": { ... },
--                  "Wallet": { ..., "Transaction_Amount": <decimal>, "Bonus_Amount": <decimal> },
--                  "Successful_Transactions": <int>,
--                  "Total_Transactions": <int>,
--                  "KYC_Status": "<string>"
--              }
-- Notes:
--              - DecryptByPassPhrase is non-deterministic, so this function
--                cannot be schema-bound and cannot be used in indexed views
--                or computed columns.
--              - WITH (NOLOCK) hints are preserved from the original queries;
--                they allow dirty reads and should only be used where eventual
--                consistency is acceptable (e.g., reporting/dashboard use).
--              - Transaction_Amount is the sum of requested_amount from
--                Payo_Deposit_Requests for the user, and is nested inside the
--                Wallet block. ISNULL guards against no deposit-request rows
--                (SUM would otherwise return NULL), defaulting to 0.
--              - Bonus_Amount is derived, not stored: Available_Balance minus
--                Transaction_Amount, nested inside the Wallet block.
-- =============================================================================
CREATE FUNCTION [dbo].[GetUserDetailsJson]
(
    @UserId INT,               -- User to retrieve details for
    @Key    NVARCHAR(MAX)      -- Decryption passphrase for encrypted columns
)
RETURNS NVARCHAR(MAX)
AS
BEGIN

    -- -------------------------------------------------------------------
    -- Variable declarations
    -- -------------------------------------------------------------------
    DECLARE @Profile           NVARCHAR(MAX);  -- JSON block: user profile info
    DECLARE @Wallet            NVARCHAR(MAX);  -- JSON block: wallet info
    DECLARE @TransactionAmount DECIMAL(38, 18); -- Sum of requested deposit amounts
    DECLARE @SuccessfulTxns    INT;            -- Count of successful transactions
    DECLARE @TotalTxns         INT;            -- Count of all transactions
    DECLARE @KYCStatus         NVARCHAR(50);   -- 'KYC Completed' or 'KYC Pending'
    DECLARE @Result            NVARCHAR(MAX);  -- Final combined JSON output

    -- ---------------------------------------------------------------------
    -- 1. PROFILE DETAILS
    --    Pulls the user's registration info, decrypts mobile/email,
    --    and builds a referral QR code link.
    --    Falls back to default text when data is 'N.A.'.
    -- ---------------------------------------------------------------------
    SELECT @Profile = (
        SELECT
            -- Show a friendly message when name was not captured
            CASE
                WHEN full_name = 'N.A.' THEN 'Name not provided'
                ELSE full_name
            END AS Full_Name,

            -- Decrypt mobile number and prefix with country code
            mobile_country_code + ' - '
                + CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@Key, mobile)) AS Mobile_Number,

            -- Decrypt email; show friendly message if not provided
            CASE
                WHEN CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@Key, email_address)) = 'N.A.'
                    THEN 'Email Not Provided'
                ELSE CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@Key, email_address))
            END AS Email_Address,

            -- Default referral code to 'PAYO' if not set
            CASE
                WHEN referral_code = 'N.A.' THEN 'PAYO'
                ELSE referral_code
            END AS Referral_Code,

            -- Build a QR code image URL encoding the referral code
            CASE
                WHEN referral_code = 'N.A.'
                    THEN 'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=PAYO'
                ELSE 'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=' + referral_code
            END AS QR_Code_Link_Referral

        FROM Payo_Users_Registration WITH (NOLOCK)
        WHERE userid = @UserId
          AND isactive = 'A'
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    -- ---------------------------------------------------------------------
    -- 2. DEPOSIT REQUEST TOTAL
    --    Sums requested_amount across all of the user's deposit requests.
    --    ISNULL guards against no matching rows (SUM returns NULL), so the
    --    JSON always gets a numeric 0 instead of a null/missing field.
    -- ---------------------------------------------------------------------
    SELECT @TransactionAmount = ISNULL(SUM(requested_amount), 0)
    FROM Payo_Deposit_Requests WITH (NOLOCK)
    WHERE user_id = @UserId and status = 'A';

    -- ---------------------------------------------------------------------
    -- 3. WALLET DETAILS
    --    Pulls the user's active wallet balance, decrypts the wallet
    --    address, builds a payments QR code link from the decrypted UPI ID,
    --    and folds in the deposit-request total (@TransactionAmount) computed
    --    above so it's nested inside the Wallet JSON object.
    -- ---------------------------------------------------------------------
    SELECT @Wallet = (
        SELECT
            available_balance AS Available_Balance,

            @TransactionAmount AS Transaction_Amount,

            -- Bonus = wallet balance minus total requested deposit amount
            available_balance - @TransactionAmount AS Bonus_Amount,

            -- Decrypt wallet address
            CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@Key, address)) AS Wallet_ID,

            -- Decrypt UPI ID and embed it into a QR code image URL
            'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data='
                + CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@Key, user_upi)) AS QR_Code_Link_Payments

        FROM Payo_Wallets WITH (NOLOCK)
        WHERE status = 'A'
          AND userid = @UserId
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    -- ---------------------------------------------------------------------
    -- 4. TRANSACTION COUNTS
    --    Combined into a single table scan using conditional aggregation:
    --    - Successful_Transactions: only rows where status = 'A'
    --    - Total_Transactions: all rows regardless of status
    -- ---------------------------------------------------------------------
    SELECT
        @SuccessfulTxns = COUNT(CASE WHEN status = 'A' THEN ledger_txn_id END),
        @TotalTxns      = COUNT(ledger_txn_id)
    FROM Payo_Ledger_Transactions WITH (NOLOCK)
    WHERE created_by = @UserId;

    -- ---------------------------------------------------------------------
    -- 5. KYC STATUS
    --    A user is considered KYC-complete once they have exactly 4
    --    approved (KYC_Status_Id = 2) KYC documents on file.
    -- ---------------------------------------------------------------------
    SELECT @KYCStatus = CASE
                            WHEN COUNT(*) = 4 THEN 'KYC Completed'
                            ELSE 'KYC Pending'
                        END
    FROM Payo_User_KYC_Documents
    WHERE UserId = @UserId
      AND KYC_Status_Id = 1;

    -- ---------------------------------------------------------------------
    -- 6. COMBINE ALL SECTIONS INTO ONE JSON OBJECT
    --    JSON_QUERY is used to embed @Profile/@Wallet as nested JSON
    --    objects rather than escaped strings. ISNULL guards against
    --    a NULL sub-result (e.g. no matching wallet row) breaking the JSON,
    --    substituting an empty object '{}' instead.
    -- ---------------------------------------------------------------------
    SET @Result = (
        SELECT
            JSON_QUERY(ISNULL(@Profile, '{}')) AS Profile,
            JSON_QUERY(ISNULL(@Wallet, '{}'))  AS Wallet,
            @SuccessfulTxns                    AS Successful_Transactions,
            @TotalTxns                         AS Total_Transactions,
            @KYCStatus                         AS KYC_Status
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN @Result;

END;
GO
