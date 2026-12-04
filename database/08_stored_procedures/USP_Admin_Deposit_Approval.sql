/****** Object:  StoredProcedure [dbo].[USP_Admin_Deposit_Approval]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Procedure : USP_Admin_Deposit_Approval
--
-- Purpose:
--   Lets an authenticated back-office admin action a single pending user
--   deposit request: either APPROVE it ('A') or REJECT it ('R').
--
--   On approval, the procedure:
--     1) Marks the deposit request and its linked ledger transaction as
--        approved,
--     2) Credits the requested deposit amount to the user's wallet balance,
--     3) Credits the configured DEPB cashback bonus on top of the deposit,
--     4) Credits configured REFDB referral bonuses to the level-1 and
--        level-2 referrers (only if they have TPIN security enabled),
--     5) Writes an audit trail row recording who approved it and when.
--
--   On rejection, the procedure:
--     1) Marks the deposit request and its linked ledger transaction as
--        rejected, storing the admin-supplied rejection reason,
--     2) Writes a zero-amount Payo_Ledger_Entries row documenting the
--        rejection (no funds move) -- required because
--        Payo_Deposit_Approvals.ledger_transaction_id is NOT NULL in the
--        real schema.
--     3) Writes an audit trail row recording the rejection (no funds move,
--        no bonuses, no referral credits).
--
-- Caller contract (inputs):
--   @admin_Token       - Session token for the admin performing the action.
--                         Matched against Payo_Admin_Sessions (decrypted) to
--                         resolve which admin is calling.
--   @wallet_address     - Plaintext wallet address of the depositing user's
--                         wallet, as presented by the caller/UI. Matched
--                         against the decrypted address stored in
--                         Payo_Wallets to resolve the internal wallet_id.
--   @gateway_order_id   - The payment gateway's order/reference id for this
--                         deposit attempt. Used together with @depostuid to
--                         find the exact pending deposit request row.
--   @transactionuid     - Uid of the pending ledger transaction linked to
--                         this deposit.
--   @depostuid          - Uid of the pending deposit request itself.
--   @depost_response    - The admin's decision: 'A' = approve, 'R' = reject.
--   @reject_reaseon     - Free-text reason for rejection. Required when
--                         @depost_response = 'R'; ignored/overwritten to
--                         'N.A.' when @depost_response = 'A'.
--
--   NOTE ON PARAMETER SPELLING: @depost_response, @depostuid and
--   @reject_reaseon are misspelled ("deposit"/"reason"). They are
--   intentionally left as-is in this pass -- this procedure is a live
--   external contract, and any existing caller invoking it with named
--   parameters (e.g. "@depost_response = 'A'") would break silently if we
--   renamed them here. If a rename is wanted, it should be done as a
--   coordinated, versioned change with all call sites, not folded into a
--   bug-fix pass. Purely internal (local) variables with the same kind of
--   typos HAVE been renamed below, since nothing outside this procedure can
--   depend on their names.
--
-- Output:
--   A single JSON object (via FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) shaped
--   as { Status, Message, ... }, where Status is an HTTP-style status code
--   describing the outcome (see convention below).
--
-- HTTP-style status code convention used throughout this procedure:
--   200 - OK                      the requested action was completed.
--   400 - Bad Request             the caller sent missing/malformed/invalid
--                                  input (e.g. blank required field, an
--                                  @depost_response value that isn't 'A'/'R',
--                                  a rejection with no reason supplied).
--   401 - Unauthorized            the admin session token is missing,
--                                  malformed, or does not resolve to an
--                                  active admin session. Reserved
--                                  specifically for authentication
--                                  failures, not for "record not found" or
--                                  "bad input" situations.
--   404 - Not Found               a referenced entity (wallet, deposit
--                                  request, ledger transaction) could not be
--                                  found in the expected ("pending"/"active")
--                                  state at lookup time. Business-data
--                                  lookup failure, not an authorization
--                                  failure -- must NOT be reported as 401.
--   409 - Conflict                the deposit/ledger row passed the initial
--                                  lookup as "pending" but had already been
--                                  actioned by another request by the time
--                                  this session tried to update it (a
--                                  race between two concurrent approvals).
--                                  NEW in PASS 4 -- see change log below.
--   500 - Internal Server Error   an unexpected SQL exception was raised
--                                  (constraint violation, type-conversion
--                                  error, connectivity issue, etc.) and was
--                                  caught by the CATCH block below.
--
-- =============================================================================
-- CHANGE LOG - PASS 4 (this revision)
-- =============================================================================
--  1. BUG FIX (race condition / lost update): steps 5-7 confirm the wallet,
--     deposit request, and ledger transaction are in the expected state
--     using plain SELECTs, but the actual state-changing UPDATEs in Step 9
--     happen later, inside a separate transaction. Between the check and
--     the update, another session could have already actioned the same
--     deposit. The old code never checked @@ROWCOUNT after those UPDATEs,
--     so a "lost" update would silently fall through and still credit the
--     wallet / write approval rows for a deposit that was, in reality,
--     already processed by someone else -- a double-credit risk.
--     FIX: capture @@ROWCOUNT immediately after each of the two Step 9
--     UPDATEs; if either affected zero rows, ROLLBACK and return 409
--     Conflict instead of proceeding.
--  2. BUG FIX (inconsistent rounding): the level-2 referral (REFDB2)
--     percentage-bonus calculation rounded to 4 decimal places while the
--     DEPB and level-1 referral (REFDB) calculations round to 2, and the
--     underlying column/variable is DECIMAL(18,2). Standardized to 2.
--  3. HARDENING: @scheme_id and @total_redemptions are now explicitly
--     reset to NULL immediately before each of the three bonus-scheme
--     lookups (DEPB, REFDB, REFDB2), matching the existing reset pattern
--     already used for @bonus_type/@bonus_desc/@bonus_val. Currently
--     harmless because crediting is gated behind "@bonus_type IS NOT
--     NULL", but prevents a stale scheme id/redemption count from a
--     previous lookup ever being used if that gating logic changes later.
--  4. RENAMED internal (local DECLARE) variables only -- no parameter or
--     table/column names were touched, since those are part of the live
--     external contract / physical schema and out of scope for a bug-fix
--     pass:
--       @reuested_amount    -> @requested_amount
--       @bal_percent_bonus  -> @computed_bonus_amount   (name previously
--            implied "percentage" but this variable also holds flat-AMOUNT
--            bonus values)
--       @level1_referal     -> @level1_referrer
--       @level2_referal     -> @level2_referrer
--       @tot_redemptions    -> @total_redemptions
--  5. Re-flowed/normalized whitespace and indentation throughout to a
--     consistent 4-space style (the DECLARE block in particular had
--     several variables declared on one line with trailing comments
--     jammed against code -- split out for readability).
--  6. Expanded/clarified comments throughout, including the status-code
--     convention block (added 409) and the parameter-spelling note above.
-- =============================================================================
-- CHANGE LOG - PASS 3 (prior revision)
-- =============================================================================
--  1. FIXED (error 515 - "Cannot insert the value NULL into column
--     'ledger_transaction_id', table 'Payo.dbo.Payo_Deposit_Approvals'"):
--     confirmed the NULLABILITY ASSUMPTION flagged in PASS 1/2 was WRONG --
--     the real column is NOT NULL. Every rejection was crashing on the
--     Payo_Deposit_Approvals INSERT because @deposit_entry_id stayed NULL
--     (rejections never created a Payo_Ledger_Entries row).
--  2. Added an ELSE branch to the "IF @depost_response = 'A'" block in
--     Step 9: rejections now insert a zero-amount Payo_Ledger_Entries row
--     (entry_details = 'Deposit rejected - ' + @reject_reaseon,
--     amount = 0, balance_after = @avail_bal unchanged) purely so
--     @deposit_entry_id is populated and the FK is satisfied. No wallet
--     balance is touched on rejection.
--  3. NOTE FOR REVIEW: this creates a 0-amount Payo_Ledger_Entries row for
--     every rejection. If any downstream reporting/reconciliation logic
--     sums or filters Payo_Ledger_Entries.amount without expecting
--     zero-value rows, please verify it tolerates this before relying on
--     it in production. Alternative fix (not applied): relax
--     Payo_Deposit_Approvals.ledger_transaction_id to NULLable instead.
-- =============================================================================
-- CHANGE LOG - PASS 2 (prior revision)
-- =============================================================================
--  1. DEPB bonus lookup/calculation is gated behind @depost_response = 'A'.
--  2. FIXED DOUBLE-CREDIT BUG on flat-AMOUNT DEPB bonuses.
--  3. @bonus_val declared as DECIMAL(18,4) instead of bare DECIMAL(18,0).
--  4. @bonus_type / @bonus_desc / @bonus_val explicitly reset before EVERY
--     bonus-scheme lookup (DEPB, REFDB level-1, REFDB level-2).
--  5. Added explicit guard: no active bonus-scheme row => bonus skipped.
--  6. Payo_Deposit_Approvals audit INSERT moved out of the "IF = 'A'"
--     block so it genuinely runs once per decision (approve OR reject).
--  7. Referral-bonus blocks (REFDB level-1/level-2) gated behind
--     @depost_response = 'A' (previously ran unconditionally).
--  8. Referral blocks now persist computed balance back to Payo_Wallets.
--  9. Referral blocks now increment @avail_bal in BOTH the PERCENTAGE and
--     flat-AMOUNT branches (was previously flat-AMOUNT only).
-- 10. Reordered so audit-trail insert runs while @walletid still holds the
--     DEPOSITOR's wallet id, before referral blocks reuse @walletid.
-- 11. Removed unused dead-code variable @percentage_bonus.
-- 12. Normalized keyword casing/indentation; explicit INNER JOIN syntax.
-- 13. Moved @InsertedEntries table-variable declaration to top-level
--     DECLARE block.
-- 14. Renamed @bonus_tyep -> @bonus_type (safe, internal-only).
-- 15. FLAGGED, NOT SILENTLY CHANGED -- FORMULA ASSUMPTION: DEPB/REFDB
--     percentage bonuses computed as "@requested_amount * (@bonus_val/100)".
--     This assumes Payo_Bonus_Schemes.bonus_percentage stores a WHOLE
--     percentage (e.g. 20 for 20%). *** STILL UNVERIFIED *** -- please
--     confirm against real data; if the column instead stores a fraction
--     (0.20 for 20%), remove the "/100" from all three call sites.
-- =============================================================================
-- CHANGE LOG - PASS 1 (earliest revision)
-- =============================================================================
--  1. Step 1: fixed LTRIM/RTRIM normalization to operate on @wallet_address
--     (VARCHAR) instead of @walletid (BIGINT).
--  2. Step 2: missing-field validation returns 400 for non-auth fields,
--     401 reserved strictly for a missing/invalid admin token. Added check
--     that @depost_response must be exactly 'A' or 'R'.
--  3. Step 3: blank @reject_reaseon on a genuine rejection now correctly
--     rejected with 400.
--  4. Step 5: wallet lookup now correctly matches @wallet_address; a
--     missing/inactive wallet is now 404, not 401.
--  5. Step 9: approval check now correctly tests @depost_response = 'A'
--     (was testing @reject_reaseon = 'A').
--  6. Step 9: @avail_bal is now persisted back to Payo_Wallets.
--  7. Step 9: Payo_Ledger_Entries.entry_id stores short codes.
--  9. Step 9: Payo_Deposit_Approvals.ledger_transaction_id now correctly
--     references Payo_Ledger_Entries.ledger_entry_id via OUTPUT ... INTO.
-- 10. source_address on the audit row stores the real @wallet_address.
-- 11. requires_manual_review passed as 0 (bit/boolean).
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_Admin_Deposit_Approval]
    @admin_Token       VARCHAR(250),   -- admin's session token (encrypted match against Payo_Admin_Sessions)
    @wallet_address     VARCHAR(200),   -- plaintext wallet address supplied by caller; matched against the DECRYPTED address column in Payo_Wallets
    @gateway_order_id   VARCHAR(250),   -- payment gateway order/reference id for the deposit attempt
    @transactionuid     VARCHAR(100),   -- uid of the pending ledger transaction linked to this deposit
    @depostuid          VARCHAR(100),   -- uid of the pending deposit request being actioned
    @depost_response    VARCHAR(20),    -- admin decision: must resolve to 'A' (approve) or 'R' (reject)
    @reject_reaseon     VARCHAR(MAX)    -- rejection reason text; required only when @depost_response = 'R'
AS
BEGIN
    -- SET NOCOUNT ON suppresses the "(N rows affected)" messages that SQL
    -- Server would otherwise emit after every INSERT/UPDATE below. Those
    -- messages count as extra result sets and can confuse client code that
    -- expects exactly one JSON result set back from this procedure.
    SET NOCOUNT ON;

    ----------------------------------------------------------------------
    -- Variable declarations
    ----------------------------------------------------------------------

    -- Symmetric-key passphrase used with DecryptByPassPhrase() to decrypt
    -- the encrypted session_token / address columns so they can be compared
    -- against the plaintext values supplied by the caller. NOTE: storing a
    -- literal passphrase in source code is a pre-existing security concern
    -- and is out of scope for this bug-fix pass, but is worth flagging to
    -- the team (ideally sourced from a secrets store / key vault rather
    -- than hard-coded here).
    DECLARE @PassPhrase VARCHAR(100) = 'Key';

    -- Accumulate at most one validation/lookup error as we go. As soon as
    -- @ErrorMsg is non-NULL, every subsequent validation step below is
    -- skipped (they're all gated behind "IF @ErrorMsg IS NULL"), so only
    -- the FIRST problem encountered is ever reported back to the caller.
    DECLARE @ErrorMsg   VARCHAR(500) = NULL;
    DECLARE @StatusCode INT          = NULL;

    -- Resolved from the admin's session token (Step 4 below).
    DECLARE @adminid    BIGINT       = NULL;
    DECLARE @admin_name VARCHAR(200) = NULL;

    -- Resolved from the wallet lookup (Step 5 below).
    DECLARE @uid       BIGINT        = NULL;  -- owning user id of the wallet (Payo_Wallets.userid)
    DECLARE @walletid  BIGINT        = NULL;  -- internal numeric wallet id (Payo_Wallets.wallet_id) -- NOT the same value as @wallet_address!
    DECLARE @avail_bal DECIMAL(18,2) = NULL;  -- running available_balance for whichever wallet is currently being credited

    -- Resolved from the deposit request / ledger transaction rows (Step 8 below).
    DECLARE @ledger_id       BIGINT        = NULL;  -- Payo_Ledger_Transactions.ledger_txn_id (the pending transaction record)
    DECLARE @deposit_id      BIGINT        = NULL;
    DECLARE @requested_amount DECIMAL(18,2) = NULL; -- amount of the original deposit request

    -- Cashback / referral bonus working variables, reused across the DEPB
    -- lookup and the two REFDB lookups. DECIMAL(18,4) is specified
    -- EXPLICITLY (see PASS 2 item 3) because a bare "DECIMAL" defaults to
    -- DECIMAL(18,0) in SQL Server -- zero digits after the decimal point --
    -- which would silently zero out or truncate fractional percentages.
    DECLARE @computed_bonus_amount DECIMAL(18,2) = NULL; -- final computed bonus amount for whichever scheme is currently active (percentage result OR flat amount)
    DECLARE @bonus_type VARCHAR(50)  = NULL;  -- 'PERCENTAGE' or flat-AMOUNT, from Payo_Bonus_Schemes.bonus_type
    DECLARE @bonus_desc VARCHAR(500) = NULL;  -- Payo_Bonus_Schemes.description, used as the ledger entry_details text
    DECLARE @bonus_val  DECIMAL(18,4) = 0;    -- Payo_Bonus_Schemes.bonus_percentage or .bonus_amount, depending on @bonus_type
    DECLARE @scheme_id  BIGINT = NULL;
    DECLARE @award_id   BIGINT = NULL;
    DECLARE @total_redemptions BIGINT = NULL;

    -- Populated in Step 9 with the identity value generated when the
    -- DEPOSIT_CREDIT row (approval) or the rejection placeholder row
    -- (rejection) is inserted into Payo_Ledger_Entries. This is what
    -- FK_Payo_Deposit_Approvals_Payo_Ledger_Entries actually points at --
    -- NOT @ledger_id (that FK targets Payo_Ledger_Transactions, a
    -- completely different table). As of PASS 3 this is populated for
    -- BOTH approvals and rejections, since the column is NOT NULL.
    DECLARE @deposit_entry_id BIGINT = NULL;
    DECLARE @bonus_uid NVARCHAR(300) = NULL;

    -- Level-1 / level-2 upline referrer user ids for the depositing user,
    -- resolved in Step 8 and used (approvals only) to credit REFDB bonuses.
    DECLARE @level1_referrer BIGINT = 0;
    DECLARE @level2_referrer BIGINT = 0;

    -- Holds the identity values generated when a Payo_Ledger_Entries row is
    -- inserted (approval credit row, DEPB/REFDB bonus rows via OUTPUT, or
    -- the PASS 3 rejection placeholder row). Declared up top for
    -- consistency with the rest of the DECLARE block.
    DECLARE @InsertedEntries TABLE (ledger_entry_id BIGINT);

    -- Row-count captures used to detect a lost update (see PASS 4 item 1).
    DECLARE @DepositRowsAffected INT = 0;
    DECLARE @LedgerRowsAffected  INT = 0;

    -- Standard SQL Server error-diagnostic variables, populated in the
    -- CATCH block from the built-in ERROR_*() functions.
    DECLARE @ErrNumber   INT;
    DECLARE @ErrSeverity INT;
    DECLARE @ErrState    INT;
    DECLARE @ErrLine     INT;
    DECLARE @ErrMessage  NVARCHAR(4000);

    BEGIN TRY

        ------------------------------------------------------------------
        -- STEP 1: Normalize all string inputs.
        ------------------------------------------------------------------
        SET @admin_Token      = LTRIM(RTRIM(ISNULL(@admin_Token, '')));
        SET @wallet_address   = LTRIM(RTRIM(ISNULL(@wallet_address, '')));
        SET @gateway_order_id = LTRIM(RTRIM(ISNULL(@gateway_order_id, '')));
        SET @transactionuid   = LTRIM(RTRIM(ISNULL(@transactionuid, '')));
        SET @depostuid        = LTRIM(RTRIM(ISNULL(@depostuid, '')));
        SET @depost_response  = UPPER(LTRIM(RTRIM(ISNULL(@depost_response, ''))));
        SET @reject_reaseon   = LTRIM(RTRIM(ISNULL(@reject_reaseon, '')));

        ------------------------------------------------------------------
        -- STEP 2: Required-field presence validation.
        -- Checked in order: admin token, wallet address, gateway order id,
        -- transaction uid, deposit uid, response value, response validity.
        -- Only 401 for a genuinely missing/invalid admin token; everything
        -- else is a 400 Bad Request describing exactly which field failed.
        ------------------------------------------------------------------
        IF @admin_Token = ''
        BEGIN
            SET @StatusCode = 401;   -- 401 Unauthorized: no/blank admin session token
            SET @ErrorMsg   = 'Session Expired';
        END
        ELSE IF @wallet_address = ''
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg   = 'Wallet address is required';
        END
        ELSE IF @gateway_order_id = ''
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg   = 'Gateway order id is required';
        END
        ELSE IF @transactionuid = ''
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg   = 'Transaction uid is required';
        END
        ELSE IF @depostuid = ''
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg   = 'Deposit uid is required';
        END
        ELSE IF @depost_response = ''
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg   = 'Deposit response is required';
        END
        ELSE IF @depost_response NOT IN ('A', 'R')
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg   = 'Deposit response must be either ''A'' (Approve) or ''R'' (Reject)';
        END

        ------------------------------------------------------------------
        -- STEP 3: Rejection-reason business rule.
        -- Only normalize to 'N.A.' for approvals; rejections require a
        -- genuine, non-blank reason or a 400 is raised.
        ------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            IF @depost_response = 'A'
            BEGIN
                SET @reject_reaseon = 'N.A.';
            END
            ELSE -- @depost_response = 'R'
            BEGIN
                IF @reject_reaseon = ''
                BEGIN
                    SET @ErrorMsg   = 'Reason for rejection is required';
                    SET @StatusCode = 400;
                END
            END
        END

        ------------------------------------------------------------------
        -- STEP 4: Resolve the calling admin from their session token.
        ------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT @adminid = admin_id
            FROM   Payo_Admin_Sessions WITH (NOLOCK)
            WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_Token
              AND  is_active = 'A'
              AND  expires_at > GETDATE();

            IF @adminid IS NULL
            BEGIN
                SET @ErrorMsg   = 'Session expired';
                SET @StatusCode = 401;
            END
        END

        ------------------------------------------------------------------
        -- STEP 5: Resolve and validate the target wallet.
        ------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            IF NOT EXISTS (
                SELECT 1
                FROM   Payo_Wallets WITH (NOLOCK)
                WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, address)) = @wallet_address
                  AND  status = 'A'
            )
            BEGIN
                SET @ErrorMsg   = 'Wallet is not activated';
                SET @StatusCode = 404;
            END
            ELSE
            BEGIN
                SELECT
                    @uid       = userid,
                    @walletid  = wallet_id,
                    @avail_bal = available_balance
                FROM   Payo_Wallets WITH (NOLOCK)
                WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, address)) = @wallet_address
                  AND  status = 'A';
            END
        END

        ------------------------------------------------------------------
        -- STEP 6: Validate the deposit request is still awaiting action.
        ------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            IF NOT EXISTS (
                SELECT 1
                FROM   Payo_Deposit_Requests WITH (NOLOCK)
                WHERE  deposti_uid = @depostuid
                  AND  status = 'P'
                  AND  gateway_order_id = @gateway_order_id
            )
            BEGIN
                SET @ErrorMsg   = 'Deposit request not found or already processed';
                SET @StatusCode = 404;
            END
        END

        ------------------------------------------------------------------
        -- STEP 7: Validate the linked ledger transaction is still pending.
        ------------------------------------------------------------------
        IF @ErrorMsg IS NULL
        BEGIN
            IF NOT EXISTS (
                SELECT 1
                FROM   Payo_Ledger_Transactions WITH (NOLOCK)
                WHERE  transaction_uid = @transactionuid
                  AND  status = 'P'
                  AND  created_by = @uid
            )
            BEGIN
                SET @ErrorMsg   = 'Ledger transaction not found or already processed';
                SET @StatusCode = 404;
            END
        END

        ------------------------------------------------------------------
        -- Early exit: if ANY of the checks above (steps 2-7) set an error,
        -- return it now as a single JSON object and stop.
        --
        -- NOTE: steps 5-7 above only prove the rows were in the expected
        -- state at SELECT time under NOLOCK; they are not a guarantee that
        -- they will still be in that state when Step 9 issues its UPDATEs.
        -- That gap is closed with the @@ROWCOUNT checks added in PASS 4,
        -- inside Step 9 below.
        ------------------------------------------------------------------
        IF @ErrorMsg IS NOT NULL
        BEGIN
            SELECT (
                SELECT
                    @StatusCode AS Status,
                    @ErrorMsg   AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        ------------------------------------------------------------------
        -- STEP 8: Load the remaining values needed to process the decision.
        ------------------------------------------------------------------
        SELECT @ledger_id = ledger_txn_id
        FROM   Payo_Ledger_Transactions WITH (NOLOCK)
        WHERE  transaction_uid = @transactionuid
          AND  status = 'P';

        SELECT
            @requested_amount = requested_amount,
            @deposit_id       = deposit_id
        FROM   Payo_Deposit_Requests WITH (NOLOCK)
        WHERE  deposti_uid = @depostuid
          AND  status = 'P'
          AND  gateway_order_id = @gateway_order_id;

        SELECT @admin_name = first_name + ' ' + last_name
        FROM   Payo_Admins WITH (NOLOCK)
        WHERE  admin_id = @adminid
          AND  isActive = 'A';

        -- Resolve the depositing user's level-1 and level-2 upline
        -- referrers (used later, approvals only, for REFDB bonuses).
        SELECT
            @level1_referrer = ISNULL(R1.userid, 0),
            @level2_referrer = ISNULL(R2.userid, 0)
        FROM       Payo_Users_Registration U  WITH (NOLOCK)
        LEFT JOIN  Payo_Users_Registration R1 WITH (NOLOCK) ON R1.userid = U.referred_by_userid  AND R1.isactive = 'A'
        LEFT JOIN  Payo_Users_Registration R2 WITH (NOLOCK) ON R2.userid = R1.referred_by_userid AND R2.isactive = 'A'
        WHERE  U.userid   = @uid
          AND  U.isactive = 'A';

        -- Deposit cashback (DEPB) bonus is only relevant on the approval
        -- path -- compute it only when we're actually going to use it
        -- (PASS 2 item 1).
        IF @depost_response = 'A'
        BEGIN
            -- Reset before the lookup (PASS 2 item 4 / PASS 4 item 3): a
            -- bare SELECT that matches zero rows leaves these variables
            -- untouched rather than NULLing them out, which would
            -- otherwise let a later REFDB lookup silently reuse DEPB's
            -- leftover values.
            SET @bonus_type            = NULL;
            SET @bonus_desc            = NULL;
            SET @bonus_val             = 0;
            SET @computed_bonus_amount = 0;
            SET @scheme_id             = NULL;
            SET @total_redemptions     = NULL;

            SELECT
                @scheme_id         = scheme_id,
                @total_redemptions = total_redemptions_so_far,
                @bonus_type        = bonus_type,
                @bonus_desc        = description,
                @bonus_val         = CASE WHEN bonus_type = 'PERCENTAGE' THEN bonus_percentage ELSE bonus_amount END
            FROM   Payo_Bonus_Schemes WITH (NOLOCK)
            WHERE  is_active   = 'A'
              AND  scheme_code = 'DEPB';

            IF @bonus_type IS NULL
            BEGIN
                -- No active DEPB scheme configured (PASS 2 item 5): skip
                -- the bonus entirely rather than crediting a stale/zero
                -- amount as though it were intentional.
                SET @computed_bonus_amount = 0;
            END
            ELSE IF @bonus_type = 'PERCENTAGE'
            BEGIN
                -- *** FORMULA ASSUMPTION -- PLEASE VERIFY *** (PASS 2 item 15):
                -- assumes bonus_percentage is stored as a whole percentage (20 = 20%).
                SET @computed_bonus_amount = ROUND(@requested_amount * (@bonus_val / 100), 2);
            END
            ELSE
            BEGIN
                -- Flat AMOUNT bonus. NOTE: @avail_bal is intentionally NOT
                -- touched here -- it is credited exactly once, in Step 9b,
                -- to avoid the double-credit bug from the prior revision
                -- (PASS 2 item 2).
                SET @computed_bonus_amount = @bonus_val;
            END
        END

        ------------------------------------------------------------------
        -- STEP 9: Apply the decision atomically.
        ------------------------------------------------------------------
        BEGIN TRANSACTION;

            UPDATE Payo_Deposit_Requests WITH (ROWLOCK)
            SET    status         = @depost_response,
                   updated_on     = GETDATE(),
                   failure_reason = @reject_reaseon
            WHERE  deposti_uid = @depostuid
              AND  gateway_order_id = @gateway_order_id
              AND  status = 'P';

            SET @DepositRowsAffected = @@ROWCOUNT;

            UPDATE Payo_Ledger_Transactions WITH (ROWLOCK)
            SET    status = @depost_response
            WHERE  transaction_uid = @transactionuid
              AND  status = 'P'
              AND  created_by = @uid;

            SET @LedgerRowsAffected = @@ROWCOUNT;

            ------------------------------------------------------------------
            -- PASS 4 FIX: lost-update / race-condition guard.
            -- Steps 5-7 confirmed these rows LOOKED pending, but that was a
            -- point-in-time check under NOLOCK with no lock held afterwards.
            -- If another session actioned the same deposit in between, one
            -- or both UPDATEs above will have affected zero rows. Proceeding
            -- anyway would credit the wallet / write approval records for a
            -- deposit that's already been decided elsewhere -- a
            -- double-credit risk. Bail out with 409 Conflict instead.
            ------------------------------------------------------------------
            IF @DepositRowsAffected = 0 OR @LedgerRowsAffected = 0
            BEGIN
                ROLLBACK TRANSACTION;

                SELECT (
                    SELECT
                        409 AS Status,
                        'This deposit request has already been processed by another session' AS Message
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                ) AS Result;

                RETURN;
            END

            IF @depost_response = 'A'
            BEGIN
                -- 9a. Credit the originally requested deposit amount.
                SET @avail_bal = @avail_bal + @requested_amount;

                -- Capture the identity value generated for this row, since
                -- FK_Payo_Deposit_Approvals_Payo_Ledger_Entries requires it.
                INSERT INTO Payo_Ledger_Entries WITH (ROWLOCK)
                    (ledger_transaction_ID, wallet_id, entry_details, amount, balance_after, credited_on, txn_uid)
                OUTPUT INSERTED.ledger_entry_id INTO @InsertedEntries
                VALUES
                    (@ledger_id, @walletid, 'Deposit approved and credited to wallet', @requested_amount, @avail_bal, GETDATE(), @depostuid);

                SELECT @deposit_entry_id = ledger_entry_id FROM @InsertedEntries;

                -- 9b. Credit the DEPB cashback bonus, if any was computed
                -- above in Step 8. Credited exactly once here.
                IF @computed_bonus_amount > 0
                BEGIN
                    SET @avail_bal = @avail_bal + @computed_bonus_amount;
                    SET @bonus_uid = dbo.fn_GenerateTransactionId('BONUS', @uid);

                    INSERT INTO Payo_Ledger_Entries WITH (ROWLOCK)
                        (ledger_transaction_ID, wallet_id, entry_details, amount, balance_after, credited_on, txn_uid)
                    VALUES
                        (@ledger_id, @walletid, @bonus_desc, @computed_bonus_amount, @avail_bal, GETDATE(), @bonus_uid);

                    INSERT INTO Payo_User_Bonus_Awards WITH (ROWLOCK)
                        (scheme_id, userid, related_userid, awarded_amount, currency_code, status, reference_note, created_on, credited_on)
                    VALUES
                        (@scheme_id, @uid, @uid, @computed_bonus_amount, 207, 'A', @bonus_desc, GETDATE(), GETDATE());

                    SET @award_id = SCOPE_IDENTITY();

                    INSERT INTO Payo_Bonus_Transactions WITH (ROWLOCK)
                        (award_id, userid, amount, currency_code, status, wallet_txn_ref_id, created_on, processed_on, failure_reason, bonus_txn_uid)
                    VALUES
                        (@award_id, @uid, @computed_bonus_amount, 207, 'A', @walletid, GETDATE(), GETDATE(), 'N.A.', @bonus_uid);

                    UPDATE Payo_Bonus_Schemes WITH (ROWLOCK)
                    SET    total_redemptions_so_far = @total_redemptions + 1
                    WHERE  scheme_id = @scheme_id
                      AND  is_active = 'A';
                END

                -- Persist the final computed balance back to the wallet.
                UPDATE Payo_Wallets WITH (ROWLOCK)
                SET    available_balance = @avail_bal
                WHERE  wallet_id = @walletid;
            END
            ELSE
            BEGIN
                ------------------------------------------------------------
                -- 9a-R. Rejection path (PASS 3 fix for error 515).
                --
                -- No funds move on a rejection, but
                -- Payo_Deposit_Approvals.ledger_transaction_id is NOT NULL
                -- in the real schema. To satisfy that constraint without
                -- relaxing the column, write a zero-amount
                -- Payo_Ledger_Entries row that documents the rejection
                -- (entry_details includes the admin-supplied reason).
                -- balance_after = @avail_bal, unchanged, since nothing was
                -- credited.
                ------------------------------------------------------------
                INSERT INTO Payo_Ledger_Entries WITH (ROWLOCK)
                    (ledger_transaction_ID, wallet_id, entry_details, amount, balance_after, credited_on)
                OUTPUT INSERTED.ledger_entry_id INTO @InsertedEntries
                VALUES
                    (@ledger_id, @walletid, 'Deposit rejected - ' + @reject_reaseon, 0, @avail_bal, GETDATE());

                SELECT @deposit_entry_id = ledger_entry_id FROM @InsertedEntries;
            END

            ----------------------------------------------------------------
            -- Audit trail: one row per decision (approve OR reject).
            -- Runs for BOTH outcomes (PASS 2 item 6) -- must happen while
            -- @walletid still refers to the DEPOSITOR's wallet, i.e. before
            -- the referral blocks below reuse @walletid for the referrers.
            --
            -- @deposit_entry_id is now populated for BOTH branches above
            -- (PASS 3), so this INSERT no longer fails on rejections.
            ----------------------------------------------------------------
            INSERT INTO Payo_Deposit_Approvals WITH (ROWLOCK)
                (deposit_uuid, user_id, wallet_id, source_address, amount, bonous_amount, fee_amount,
                 status, requires_manual_review, approved_by, approved_by_name, ledger_transaction_id,
                 created_on, updated_on)
            VALUES
                (@deposit_id,
                 @uid,
                 @walletid,
                 @wallet_address,
                 @requested_amount,
                 CASE WHEN @depost_response = 'A' THEN @computed_bonus_amount ELSE 0 END,
                 0,
                 @depost_response,
                 0,
                 @adminid,
                 @admin_name,
                 @deposit_entry_id,   -- FK -> Payo_Ledger_Entries.ledger_entry_id; populated for approve AND reject as of PASS 3
                 GETDATE(), GETDATE());

            ----------------------------------------------------------------
            -- Referral (REFDB) bonuses -- approvals only (PASS 2 item 7).
            -- Each block: resolve the referrer's own wallet/balance, apply
            -- the same PERCENTAGE-vs-AMOUNT logic as DEPB above, write the
            -- ledger entry, AND persist the new balance back to
            -- Payo_Wallets (PASS 2 item 8).
            ----------------------------------------------------------------
            IF @depost_response = 'A'
            BEGIN
                -- Level-1 referrer, only if they have TPIN security enabled.
                IF EXISTS (
                    SELECT 1
                    FROM       Payo_Wallets w WITH (NOLOCK)
                    INNER JOIN Payo_User_Security_Pins p WITH (NOLOCK) ON p.userid = w.userid
                    WHERE  w.status = 'A'
                      AND  p.tpin_enabled = 'Y'
                      AND  w.userid = @level1_referrer
                )
                BEGIN
                    SET @bonus_type        = NULL;
                    SET @bonus_desc        = NULL;
                    SET @bonus_val         = 0;
                    SET @scheme_id         = NULL;
                    SET @total_redemptions = NULL;

                    SELECT
                        @scheme_id         = scheme_id,
                        @total_redemptions = total_redemptions_so_far,
                        @bonus_type        = bonus_type,
                        @bonus_desc        = description,
                        @bonus_val         = CASE WHEN bonus_type = 'PERCENTAGE' THEN bonus_percentage ELSE bonus_amount END
                    FROM   Payo_Bonus_Schemes WITH (NOLOCK)
                    WHERE  is_active   = 'A'
                      AND  scheme_code = 'REFDB';

                    IF @bonus_type IS NOT NULL
                    BEGIN
                        SELECT
                            @avail_bal = available_balance,
                            @walletid  = wallet_id
                        FROM   Payo_Wallets WITH (NOLOCK)
                        WHERE  status = 'A'
                          AND  userid = @level1_referrer;

                        IF @bonus_type = 'PERCENTAGE'
                            -- *** FORMULA ASSUMPTION -- PLEASE VERIFY *** (PASS 2 item 15)
                            SET @computed_bonus_amount = ROUND(@requested_amount * (@bonus_val / 100), 2);
                        ELSE
                            SET @computed_bonus_amount = @bonus_val;

                        -- Incremented for BOTH branches now (PASS 2 item 9).
                        SET @avail_bal = @avail_bal + @computed_bonus_amount;
                        SET @bonus_uid = dbo.fn_GenerateTransactionId('BONUS', @level1_referrer);

                        INSERT INTO Payo_Ledger_Entries WITH (ROWLOCK)
                            (ledger_transaction_ID, wallet_id, entry_details, amount, balance_after, credited_on, txn_uid)
                        VALUES
                            (@ledger_id, @walletid, @bonus_desc, @computed_bonus_amount, @avail_bal, GETDATE(), @bonus_uid);

                        INSERT INTO Payo_User_Bonus_Awards WITH (ROWLOCK)
                            (scheme_id, userid, related_userid, awarded_amount, currency_code, status, reference_note, created_on, credited_on)
                        VALUES
                            (@scheme_id, @level1_referrer, @uid, @computed_bonus_amount, 207, 'A', @bonus_desc, GETDATE(), GETDATE());

                        SET @award_id = SCOPE_IDENTITY();

                        INSERT INTO Payo_Bonus_Transactions WITH (ROWLOCK)
                            (award_id, userid, amount, currency_code, status, wallet_txn_ref_id, created_on, processed_on, failure_reason, bonus_txn_uid)
                        VALUES
                            (@award_id, @level1_referrer, @computed_bonus_amount, 207, 'A', @walletid, GETDATE(), GETDATE(), 'N.A.', @bonus_uid);

                        UPDATE Payo_Bonus_Schemes WITH (ROWLOCK)
                        SET    total_redemptions_so_far = @total_redemptions + 1
                        WHERE  scheme_id = @scheme_id
                          AND  is_active = 'A';

                        UPDATE Payo_Wallets WITH (ROWLOCK)
                        SET    available_balance = @avail_bal
                        WHERE  wallet_id = @walletid;
                    END
                END

                -- Level-2 referrer, only if they have TPIN security enabled.
                IF EXISTS (
                    SELECT 1
                    FROM       Payo_Wallets w WITH (NOLOCK)
                    INNER JOIN Payo_User_Security_Pins p WITH (NOLOCK) ON p.userid = w.userid
                    WHERE  w.status = 'A'
                      AND  p.tpin_enabled = 'Y'
                      AND  w.userid = @level2_referrer
                )
                BEGIN
                    SET @bonus_type        = NULL;
                    SET @bonus_desc        = NULL;
                    SET @bonus_val         = 0;
                    SET @scheme_id         = NULL;
                    SET @total_redemptions = NULL;

                    SELECT
                        @scheme_id         = scheme_id,
                        @total_redemptions = total_redemptions_so_far,
                        @bonus_type        = bonus_type,
                        @bonus_desc        = description,
                        @bonus_val         = CASE WHEN bonus_type = 'PERCENTAGE' THEN bonus_percentage ELSE bonus_amount END
                    FROM   Payo_Bonus_Schemes WITH (NOLOCK)
                    WHERE  is_active   = 'A'
                      AND  scheme_code = 'REFDB2';

                    IF @bonus_type IS NOT NULL
                    BEGIN
                        SELECT
                            @avail_bal = available_balance,
                            @walletid  = wallet_id
                        FROM   Payo_Wallets WITH (NOLOCK)
                        WHERE  status = 'A'
                          AND  userid = @level2_referrer;

                        IF @bonus_type = 'PERCENTAGE'
                            -- *** FORMULA ASSUMPTION -- PLEASE VERIFY *** (PASS 2 item 15)
                            -- PASS 4 FIX: was ROUND(..., 4) here, inconsistent
                            -- with DEPB/REFDB level-1 (both round to 2) and
                            -- with the underlying DECIMAL(18,2) columns.
                            SET @computed_bonus_amount = ROUND(@requested_amount * (@bonus_val / 100), 2);
                        ELSE
                            SET @computed_bonus_amount = @bonus_val;

                        SET @avail_bal = @avail_bal + @computed_bonus_amount;
                        SET @bonus_uid = dbo.fn_GenerateTransactionId('BONUS', @level2_referrer);

                        INSERT INTO Payo_Ledger_Entries WITH (ROWLOCK)
                            (ledger_transaction_ID, wallet_id, entry_details, amount, balance_after, credited_on, txn_uid)
                        VALUES
                            (@ledger_id, @walletid, @bonus_desc, @computed_bonus_amount, @avail_bal, GETDATE(), @bonus_uid);

                        INSERT INTO Payo_User_Bonus_Awards WITH (ROWLOCK)
                            (scheme_id, userid, related_userid, awarded_amount, currency_code, status, reference_note, created_on, credited_on)
                        VALUES
                            (@scheme_id, @level2_referrer, @uid, @computed_bonus_amount, 207, 'A', @bonus_desc, GETDATE(), GETDATE());

                        SET @award_id = SCOPE_IDENTITY();

                        INSERT INTO Payo_Bonus_Transactions WITH (ROWLOCK)
                            (award_id, userid, amount, currency_code, status, wallet_txn_ref_id, created_on, processed_on, failure_reason, bonus_txn_uid)
                        VALUES
                            (@award_id, @level2_referrer, @computed_bonus_amount, 207, 'A', @walletid, GETDATE(), GETDATE(), 'N.A.', @bonus_uid);

                        UPDATE Payo_Bonus_Schemes WITH (ROWLOCK)
                        SET    total_redemptions_so_far = @total_redemptions + 1
                        WHERE  scheme_id = @scheme_id
                          AND  is_active = 'A';

                        UPDATE Payo_Wallets WITH (ROWLOCK)
                        SET    available_balance = @avail_bal
                        WHERE  wallet_id = @walletid;
                    END
                END
            END

        COMMIT TRANSACTION;

        ------------------------------------------------------------------
        -- STEP 10: Success response.
        ------------------------------------------------------------------
        IF @depost_response = 'A'
        BEGIN
            SELECT (
                SELECT
                    CAST(200 AS INT)                                  AS Status,
                    'Transaction Approved! Amount Credited to Wallet' AS Message,
                    @transactionuid                                   AS 'Payo Transaction ID',
                    @wallet_address                                   AS 'Wallet Address',
                    CAST(NULL AS INT)                                 AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
        END
        ELSE
        BEGIN
            SELECT (
                SELECT
                    CAST(200 AS INT)                              AS Status,
                    'Transaction Rejected! Contact Customer Care' AS Message,
                    @transactionuid                                AS 'Payo Transaction ID',
                    @wallet_address                                AS 'Wallet Address',
                    CAST(NULL AS INT)                              AS ErrorNumber
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
        END

    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SELECT
            @ErrNumber   = ERROR_NUMBER(),
            @ErrSeverity = ERROR_SEVERITY(),
            @ErrState    = ERROR_STATE(),
            @ErrLine     = ERROR_LINE(),
            @ErrMessage  = ERROR_MESSAGE();

        SELECT (
            SELECT
                500         AS Status,
                @ErrMessage AS Message,
                @ErrNumber  AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH

END
GO
