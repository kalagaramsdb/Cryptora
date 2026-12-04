/****** Object:  UserDefinedFunction [dbo].[UFN_Get_User_Deposit_History]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Function  : UFN_Get_User_Deposit_History
--
-- CHANGE LOG (this revision)
-- =============================================================================
--  9. ADDED Transaction_Amount + Bonus_Amount:
--     - Transaction_Amount = SUM(requested_amount) over Payo_Deposit_Requests
--       for this user WHERE status = 'A' (approved deposits only).
--     - Bonus_Amount = Available_Balance - Transaction_Amount.
--       *** ASSUMPTION -- PLEASE CONFIRM ***: this mirrors the sample values
--       given (117.60 balance, 98.00 transaction amount, 19.60 bonus =
--       117.60 - 98.00). Now that Payo_Bonus_Transactions is being pulled
--       into this function directly (see item 10), you may prefer
--       Bonus_Amount = SUM(b.amount) instead of this subtraction -- left
--       as-is pending confirmation.
--
-- 10. ADDED bonus credits into the Transactions array:
--     - Payo_Bonus_Transactions (status = 'A') joined to Payo_Ledger_Entries
--       is UNION ALL'd with the deposit rows, in a derived table
--       (`combined`), with FOR JSON PATH applied on top of that derived
--       table rather than directly on the UNION ALL -- SQL Server doesn't
--       allow FOR JSON on a query containing a set operator (Msg 1086).
--     - Transaction_UID prints 'Bonus id not generated' when
--       bonus_txn_uid IS NULL, otherwise the uid value itself.
--     - Gateway_Order_ID / Deposit_UID are 'N.A.' for bonus rows (deposit-only
--       columns, no gateway order / deposit record applies to a bonus credit)
--       so both halves of the UNION ALL match in column count/order/type
--       (Msg 205 otherwise). NOTE: this assumes d.gateway_order_id and
--       d.deposti_uid on the deposit side are character types (VARCHAR/
--       NVARCHAR); if either is a non-character type (e.g. UNIQUEIDENTIFIER),
--       cast 'N.A.' explicitly or the UNION ALL will fail/coerce unexpectedly.
--     - *** ASSUMPTION -- PLEASE CONFIRM ***: the sample bonus query had
--       "b.wallet_txn_ref_id = 110" hardcoded. That's been swapped for
--       uw.Wallet_Id (this user's own wallet, resolved earlier in the
--       function) so the filter is per-user rather than a fixed literal.
--       Revert to the literal if 110 was intentional.
--     - w.wallet_id added to the uw APPLY output (as Wallet_Id) since it's
--       needed for the bonus join above and wasn't previously selected.
--
-- 11. ADDED Payment_Description (entry_details) to BOTH branches:
--     - Bonus rows: entry_details from Payo_Ledger_Entries via
--       e.txn_uid = b.bonus_txn_uid (as before).
--     - Deposit rows: entry_details now also pulled from
--       Payo_Ledger_Entries, joined via le.txn_uid = l.transaction_uid
--       (the same ledger transaction already used for Transaction_UID).
--       *** ASSUMPTION -- PLEASE CONFIRM ***: used LEFT JOIN (not INNER)
--       here so a deposit lacking a ledger-entries row still returns with
--       Payment_Description = NULL rather than disappearing entirely.
--       Switch to INNER JOIN if every deposit is guaranteed to have a
--       matching ledger-entries row and you'd rather it error/drop instead.
--
-- 12. CHANGED Gateway_Order_ID / Deposit_UID on bonus rows from NULL to
--     'N.A.' per request.
--
-- 13. FIXED Payment_Description join for deposit rows (v1):
--     - Initially joined le.txn_uid = d.deposti_uid based on sample data
--       where those values matched. Confirmed to be unreliable / not the
--       real relationship -- see item 14.
--
-- 14. FIXED Payment_Description join for deposit rows (v2, final):
--     - Investigation showed Payo_Ledger_Entries.ledger_transaction_ID
--       (bigint) is the correct FK back to
--       Payo_Deposit_Requests.ledger_transaction_id (bigint) -- the same
--       FK already used elsewhere in this function to reach
--       Payo_Ledger_Transactions. The earlier txn_uid = deposti_uid join
--       was silently dropping valid rows (e.g. a rejected deposit's
--       "Deposit rejected - ok" entry was never surfaced under the old
--       join).
--     - HOWEVER: Payo_Ledger_Entries has TWO rows per approved deposit
--       sharing the same ledger_transaction_ID -- one for the deposit
--       itself ("Deposit approved and credited to wallet") and one for a
--       bonus tied to that deposit ("Deposit Bonus - Credited on
--       successful deposit... <name>"). A plain LEFT JOIN on
--       ledger_transaction_id would fan each deposit out into two rows.
--     - Switched to OUTER APPLY ... TOP 1, filtering OUT rows where
--       entry_details LIKE '%Bonus%' and ordering by ledger_entry_id ASC,
--       to pick only the deposit-specific entry.
--       *** ASSUMPTION -- PLEASE CONFIRM ***: there is no entry_type /
--       category column in Payo_Ledger_Entries to distinguish deposit vs.
--       bonus rows reliably, so this filters on entry_details text
--       content, which is fragile if wording changes upstream. If a
--       proper type/category column exists or gets added, switch to
--       filtering on that instead.
-- =============================================================================
CREATE FUNCTION [dbo].[UFN_Get_User_Deposit_History]
(
    @userid BIGINT
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @PassPhrase VARCHAR(100) = 'Key';
    DECLARE @Result     NVARCHAR(MAX);

    SELECT @Result = (
        SELECT
            uw.Full_Name,
            uw.Mobile_Number,
            uw.Wallet_Address                              AS Wallet_ID,
            CONVERT(VARCHAR(50), uw.Available_Balance)      AS Available_Balance,
            CONVERT(VARCHAR(50), amt.Transaction_Amount)    AS Transaction_Amount,
            CONVERT(VARCHAR(50), uw.Available_Balance - amt.Transaction_Amount) AS Bonus_Amount,
            ISNULL(tx_count.TotalRecords, 0)               AS TotalRecords,
            tx.Transactions
        FROM (SELECT @userid AS userid) AS base

        OUTER APPLY (
            SELECT TOP 1
                CASE WHEN r.full_name = 'N.A.'
                     THEN 'Name not available'
                     ELSE r.full_name
                END                                                             AS Full_Name,
                r.mobile_country_code + ' - '
                    + CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, r.mobile)) AS Mobile_Number,
                CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, w.address))       AS Wallet_Address,
                CAST(w.available_balance AS DECIMAL(18,2))                              AS Available_Balance,
                w.wallet_id                                                             AS Wallet_Id
            FROM   Payo_Users_Registration r WITH (NOLOCK)
            INNER JOIN Payo_Wallets w WITH (NOLOCK)
                    ON  w.userid = r.userid
                    AND w.status = 'A'
            WHERE  r.userid   = base.userid
              AND  r.isactive = 'A'
            ORDER BY w.wallet_id DESC
        ) uw

        OUTER APPLY (
            SELECT ISNULL(SUM(CAST(d2.requested_amount AS DECIMAL(18,2))), 0) AS Transaction_Amount
            FROM   Payo_Deposit_Requests d2 WITH (NOLOCK)
            WHERE  d2.user_id = base.userid
              AND  d2.status  = 'A'
        ) amt

        OUTER APPLY (
            SELECT COUNT(*) AS TotalRecords
            FROM   Payo_Deposit_Requests d WITH (NOLOCK)
            INNER JOIN Payo_Ledger_Transactions l WITH (NOLOCK)
                    ON d.ledger_transaction_id = l.ledger_txn_id
            WHERE  d.user_id = base.userid
        ) tx_count

        OUTER APPLY (
            -- FOR JSON can't sit directly on a SELECT that contains a set
            -- operator (UNION ALL), so the deposit + bonus rows are unioned
            -- in an inner derived table first, and FOR JSON PATH is applied
            -- to that combined result below.
            SELECT
                combined.Transaction_UID,
                combined.Gateway_Order_ID,
                combined.Deposit_UID,
                combined.Requested_Amount,
                combined.Payment_Status,
                combined.Payment_Description,
                combined.Payment_Date
            FROM (
                -- Deposit rows: entry_details pulled from Payo_Ledger_Entries,
                -- matched via ledger_transaction_ID = d.ledger_transaction_id
                -- (see item 14 -- this is the real FK; the earlier txn_uid /
                -- deposti_uid string match was unreliable). Each approved
                -- deposit can have TWO Payo_Ledger_Entries rows sharing the
                -- same ledger_transaction_ID (deposit entry + bonus entry),
                -- so OUTER APPLY / TOP 1 is used to pick only the
                -- deposit-specific one (excluding anything with 'Bonus' in
                -- entry_details), ordered by ledger_entry_id ASC.
                -- OUTER APPLY (not CROSS/INNER) so a deposit without any
                -- matching entry still comes through with
                -- Payment_Description = NULL, instead of disappearing.
                SELECT
                    l.transaction_uid                                          AS Transaction_UID,
                    d.gateway_order_id                                         AS Gateway_Order_ID,
                    d.deposti_uid                                              AS Deposit_UID,
                    CONVERT(VARCHAR(50), CAST(d.requested_amount AS DECIMAL(18,2))) AS Requested_Amount,
                    CASE d.Status
                        WHEN 'P' THEN 'Payment Verification In-Progress'
                        WHEN 'A' THEN 'Payment Approved'
                        WHEN 'R' THEN 'Payment Failed'
                        ELSE 'Payment Status Unknown'
                    END                                                        AS Payment_Status,
                    le.entry_details                                           AS Payment_Description,
                    d.created_on                                               AS Payment_Date
                FROM   Payo_Deposit_Requests d WITH (NOLOCK)
                INNER JOIN Payo_Ledger_Transactions l WITH (NOLOCK)
                        ON d.ledger_transaction_id = l.ledger_txn_id
                OUTER APPLY (
                    SELECT TOP 1 le2.entry_details
                    FROM   Payo_Ledger_Entries le2 WITH (NOLOCK)
                    WHERE  le2.ledger_transaction_ID = d.ledger_transaction_id
                      AND  le2.entry_details NOT LIKE '%Bonus%'
                    ORDER BY le2.ledger_entry_id ASC
                ) le
                WHERE  d.user_id = base.userid

                UNION ALL

                -- Bonus credits, merged into the same Transactions array.
                -- Gateway_Order_ID / Deposit_UID are deposit-only concepts,
                -- so bonus rows report 'N.A.' instead of NULL for these two.
                SELECT
                    CASE WHEN b.bonus_txn_uid IS NULL
                         THEN 'Bonus id not generated'
                         ELSE CONVERT(VARCHAR(50), b.bonus_txn_uid)
                    END                                                        AS Transaction_UID,
                    'N.A.'                                                     AS Gateway_Order_ID,
                    'N.A.'                                                     AS Deposit_UID,
                    CONVERT(VARCHAR(50), CAST(b.amount AS DECIMAL(18,2)))      AS Requested_Amount,
                    'Bonus Credited'                                           AS Payment_Status,
                    e.entry_details                                            AS Payment_Description,
                    b.processed_on                                             AS Payment_Date
                FROM   Payo_Bonus_Transactions b WITH (NOLOCK)
                INNER JOIN Payo_Ledger_Entries e WITH (NOLOCK)
                        ON e.txn_uid = b.bonus_txn_uid
                WHERE  b.wallet_txn_ref_id = uw.Wallet_Id
                  AND  b.status = 'A'
            ) combined
            ORDER BY combined.Payment_Date DESC
            FOR JSON PATH, INCLUDE_NULL_VALUES
        ) tx (Transactions)

        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN @Result;
END
GO
