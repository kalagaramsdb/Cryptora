/****** Object:  UserDefinedFunction [dbo].[fn_GetPendingPayoDeposits]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Function:    dbo.fn_GetPendingPayoDeposits
-- Purpose:     Returns pending deposit requests (status = 'P') along with
--              related user, wallet, and ledger transaction details.
--
-- Parameters:
--   @PassPhrase - Passphrase used to decrypt the wallet address
--                 (via DecryptByPassPhrase). Required.
--   @UserId     - Optional filter.
--                   - If NULL  -> returns rows for ALL active users.
--                   - If a value is passed -> returns rows for that user only.
--
-- Returns:
--   Table with decrypted wallet id, user name, balances, deposit info,
--   and ledger transaction reference, ordered by most recent ledger
--   transaction first.
--
-- Notes:
--   - Uses NOLOCK on Payo_Ledger_Transactions only (as in original query).
--     This can cause dirty reads on that table; retained here to match
--     original behavior, but worth revisiting for financial data integrity.
--   - Written as an inline table-valued function (iTVF) for better
--     query plan optimization compared to multi-statement TVFs.
-- =============================================
CREATE   FUNCTION [dbo].[fn_GetPendingPayoDeposits]
(
    @PassPhrase VARCHAR(100),         -- Passphrase to decrypt wallet address
    @UserId     BIGINT = NULL         -- BUGFIX: BIGINT (was INT) to match the caller's
                                       -- @userid/userid column type and avoid truncation
)
RETURNS TABLE
AS
RETURN
(
    SELECT
        -- Decrypt the wallet address using the supplied passphrase
        CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, w.address)) AS Wallet_ID,
        r.userid AS Userid,
        -- User's full name from registration table
        r.full_name AS Full_Name,

        -- Wallet's available balance, cast to FLOAT then formatted as string
        CONVERT(VARCHAR(50), CAST(w.available_balance AS FLOAT)) AS Available_Balance,

        -- Deposit request identifiers
        d.user_transaction_id AS User_Transaction_Id,
        d.gateway_order_id    AS Gateway_Order_Id,

        -- Requested deposit amount, cast to FLOAT then formatted as string
        CONVERT(VARCHAR(50), CAST(d.requested_amount AS FLOAT)) AS Requested_Amount,

        -- Ledger transaction reference and deposit uid
        l.transaction_uid AS Transaction_Uid,
        d.deposti_uid      AS Deposit_Uid,

        -- Timestamp the deposit request was created
        d.created_on AS Created_On

    FROM Payo_Users_Registration r
        -- Join wallet info for the user
        INNER JOIN Payo_Wallets w
            ON r.userid = w.userid
        -- Join deposit requests belonging to the user
        INNER JOIN Payo_Deposit_Requests d
            ON r.userid = d.user_id
        -- Join ledger transaction linked to the deposit request
        -- NOLOCK hint retained from original query (dirty read risk)
        INNER JOIN Payo_Ledger_Transactions l WITH (NOLOCK)
            ON d.ledger_transaction_id = l.ledger_txn_id

    WHERE
        r.isactive = 'A'    -- Only active users
        AND w.status = 'A'  -- Only active wallets
        AND d.status = 'P'  -- Only pending deposit requests
        AND l.status = 'P'  -- Only pending ledger transactions

        -- Optional user filter:
        -- If @UserId is NULL, this condition evaluates to TRUE for all rows (no filtering).
        -- If @UserId has a value, only rows matching that user are returned.
        AND (@UserId IS NULL OR r.userid = @UserId)

    ORDER BY l.created_on DESC
    -- OFFSET 0 ROWS required because inline TVFs don't allow a bare ORDER BY
    -- without a corresponding TOP or OFFSET/FETCH clause.
    OFFSET 0 ROWS
);
GO
