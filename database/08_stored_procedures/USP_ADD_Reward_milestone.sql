/****** Object:  StoredProcedure [dbo].[USP_ADD_Reward_milestone]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================================================
-- Author:          Venkata Ramana
-- Create date:     (not provided in original script)
-- Modified By:     Venkata Ramana
-- Modified date:   2026-09-11
--
-- Description:     Creates a new Reward Milestone slab for the partner rewards
--                   program. Restricted to an authenticated Super Admin.
--                   Performs full mandatory-field validation, numeric-format
--                   validation, session validation and role authorization
--                   BEFORE inserting the new row, then returns a single JSON
--                   payload describing the outcome (status_code, status,
--                   message, data).
--
-- Returns:         A single-row/single-column JSON result set:
--                   {
--                     "status_code": <int>,
--                     "status": "success" | "error",
--                     "message": "<text>",
--                     "data": { "milestone_id": <int>, "sequence_order": <int> } | null
--                   }
--
-- ⚠ BREAKING CHANGE — parameter names were corrected for spelling/consistency.
--   Calling code (API / app layer) MUST be updated to use the new names below.
--   Old name                 -> New name
--   ------------------------------------------------------------
--   @admin_token / @admin_Token -> @admin_token           (casing standardized)
--   @MilestoneAchieved          -> @milestone_achieved_amount
--   @BusinessSlabminamount      -> @business_slab_min_amount
--   @BusinessSlabmaxamount      -> @business_slab_max_amount
--   @slabrate                   -> @slab_rate_percent
--   @complition_bonus           -> @completion_bonus_percent   (spelling fixed)
--   @completion_bonus_after     -> @completion_bonus_after_milestone_id (clarified)
--   @RewardType                 -> @reward_type
--   @settelement_days           -> @settlement_days            (spelling fixed)
--
-- Change Log:
-- -----------------------------------------------------------------------------
-- Date         Author          Description
-- -----------  --------------  ---------------------------------------------
-- 2026-09-11   Venkata Ramana     BUG FIX (critical): original procedure executed
--                              the INSERT/COMMIT even when @ErrorMsg was set,
--                              i.e. validation failures did NOT stop the write.
--                              Insert is now wrapped in `IF @ErrorMsg IS NULL`.
-- 2026-09-11   Venkata Ramana     BUG FIX (critical): procedure never returned any
--                              result to the caller (no SELECT/OUTPUT). Added a
--                              final JSON response so callers can act on it.
-- 2026-09-11   Venkata Ramana     BUG FIX: `@RewardType = ''` and `@reward_value = ''`
--                              evaluate to NULL (not TRUE) when the parameter is
--                              NULL, so blank/omitted values slipped through.
--                              Replaced with NULL-safe ISNULL/LTRIM/RTRIM checks.
-- 2026-09-11   Venkata Ramana     BUG FIX: `updated_on` was hard-coded to
--                              CAST(0 AS DATETIME) ('1900-01-01') on every new
--                              insert. Changed to NULL (row has not been
--                              updated yet).
-- 2026-09-11   Venkata Ramana     BUG FIX: `milestone_reward_label` duplicated
--                              @reward_value twice (e.g. "50 , 50"). Now built
--                              from reward_type + reward_value.
-- 2026-09-11   Venkata Ramana     BUG FIX: @eligibility_conditions concatenation
--                              (`N'' + @eligibility_conditions`) produced NULL
--                              whenever the parameter was NULL. Fixed with
--                              ISNULL().
-- 2026-09-11   Venkata Ramana     Added TRY/CATCH around BEGIN TRAN/COMMIT with
--                              ROLLBACK on error, plus SET XACT_ABORT ON, so a
--                              failed INSERT can never leave an open
--                              transaction or a half-applied change.
-- 2026-09-11   Venkata Ramana     Replaced blanket HTTP 401 for every validation
--                              failure with correct codes: 400 (bad/missing
--                              input), 401 (missing/invalid/expired session),
--                              403 (authenticated but not authorized), 500
--                              (unexpected server/database error), 201
--                              (milestone created).
-- 2026-09-11   Venkata Ramana     Made all business parameters mandatory
--                              (removed `= NULL` defaults) except
--                              @eligibility_conditions, which is genuinely
--                              optional; added explicit NULL/blank checks for
--                              every mandatory parameter.
-- 2026-09-11   Venkata Ramana     Added missing numeric-format validation for
--                              @completion_bonus_percent and
--                              @max_payout_amount (previously unvalidated).
-- 2026-09-11   Venkata Ramana     Added business-rule check: slab max amount must
--                              be greater than slab min amount.
-- 2026-09-11   Venkata Ramana     Replaced `SELECT TOP 1 ... ORDER BY sequence_order
--                              DESC` with `SELECT MAX(sequence_order)` — same
--                              result, clearer intent, avoids relying on a sort
--                              for what is really an aggregate.
-- 2026-09-11   Venkata Ramana     Standardized indentation (4 spaces), corrected
--                              misspelled identifiers/messages, removed
--                              duplicate "Session Expired"/"Session expired"
--                              message variants.
-- 2026-09-11   Venkata Ramana     Catch-block error message returned to the
--                              caller is now generic ("unexpected error")
--                              rather than the raw ERROR_MESSAGE(), so internal
--                              schema/DB details are not leaked to API
--                              consumers; the real error is still available to
--                              server-side logging via ERROR_MESSAGE() if a
--                              logging table/call is added.
--
-- Normalization / Schema notes (for review with the DBA — not something a
-- stored procedure can fix on its own; documented here per request):
--  1. `currency_code` is hard-coded to the magic number 207. This should be a
--     foreign key to a Currency lookup table, not a literal embedded in proc
--     logic.
--  2. `eligibility_conditions` stores a JSON blob in a single column. If
--     eligibility rules become multi-valued, a child table
--     (milestone_id, condition_key, condition_value) avoids a repeating-group/
--     JSON-in-column design and keeps the schema in 1NF.
--  3. `completion_bonus_base_amount` appears to be a derived copy of another
--     row's `slab_max_amount`/`completion_bonus_base_amount`. Persisting a
--     derived value alongside its source risks update anomalies — a classic
--     BCNF violation (that attribute depends on the referenced milestone, not
--     on this row's own key). Consider computing it via a view/join instead.
--  4. `milestone_reward_label` is a derived/formatted value. Storing it is
--     redundant with `reward_type` + `reward_value`; consider generating it at
--     read time instead of persisting it.
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_ADD_Reward_milestone]
    @admin_token                            VARCHAR(MAX),   -- Mandatory: encrypted admin session token
    @partner_level_name                     VARCHAR(250),   -- Mandatory: alphabets/spaces only
    @milestone_achieved_amount              VARCHAR(250),   -- Mandatory: milestone threshold amount
    @business_slab_min_amount               VARCHAR(250),   -- Mandatory: numeric, <= max
    @business_slab_max_amount               VARCHAR(250),   -- Mandatory: numeric, > min
    @slab_rate_percent                      VARCHAR(50),    -- Mandatory: numeric percentage
    @completion_bonus_percent               VARCHAR(500),   -- Mandatory: numeric percentage
    @completion_bonus_after_milestone_id    BIGINT,         -- Mandatory: reference milestone id
    @eligibility_conditions                 NVARCHAR(MAX) = NULL, -- Optional: free-text description
    @reward_type                            VARCHAR(500),   -- Mandatory
    @reward_value                           VARCHAR(100),   -- Mandatory: numeric
    @settlement_days                        INT,            -- Mandatory: > 0
    @max_payout_amount                      VARCHAR(100)    -- Mandatory: numeric
AS
BEGIN
    -- SET NOCOUNT ON added to prevent extra result sets from
    -- interfering with SELECT statements.
    SET NOCOUNT ON;
    SET XACT_ABORT ON;   -- Guarantees an open transaction is rolled back automatically on a runtime error

    DECLARE @PassPhrase        VARCHAR(100)   = 'Key';   -- TODO: move to a managed key/certificate, not a literal
    DECLARE @ErrorMsg          VARCHAR(500)   = NULL;
    DECLARE @StatusCode        INT            = NULL;
    DECLARE @adminid           BIGINT         = NULL;
    DECLARE @description       NVARCHAR(MAX)  = NULL;
    DECLARE @next_sequence_order INT          = NULL;
    DECLARE @completion_bonus_base_amount DECIMAL(18, 2) = NULL;
    DECLARE @new_milestone_id  INT            = NULL;

    SET @admin_token = LTRIM(RTRIM(ISNULL(@admin_token, '')));

    -- ---------------------------------------------------------------
    -- 1. Mandatory-field / basic-format validation (HTTP 400 / 401)
    -- ---------------------------------------------------------------
    IF @admin_token = ''
    BEGIN
        SET @StatusCode = 401;   -- 401 Unauthorized: no session token supplied
        SET @ErrorMsg   = 'Session expired. Please login again.';
    END

    IF @ErrorMsg IS NULL AND @completion_bonus_after_milestone_id IS NULL
    BEGIN
        SET @StatusCode = 400;   -- 400 Bad Request: missing mandatory input
        SET @ErrorMsg   = 'Please provide the completion bonus reference milestone id.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@reward_type, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the reward type.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@reward_value, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the reward value.';
    END

    IF @ErrorMsg IS NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @reward_value) IS NULL
            OR @reward_value LIKE '%[^0-9.]%'
            OR @reward_value LIKE '%.%.%'
            OR (@reward_value LIKE '%.%' AND LEN(@reward_value) - CHARINDEX('.', @reward_value) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Reward value must be a valid number with a maximum of 2 decimal places.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@partner_level_name, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the partner level name.';
    END

    IF @ErrorMsg IS NULL AND @partner_level_name LIKE '%[^A-Za-z ]%'
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Partner level name should contain only alphabets and spaces.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@milestone_achieved_amount, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the milestone achieved amount.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@business_slab_min_amount, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the business slab minimum amount.';
    END

    IF @ErrorMsg IS NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @business_slab_min_amount) IS NULL
            OR @business_slab_min_amount LIKE '%[^0-9.]%'
            OR @business_slab_min_amount LIKE '%.%.%'
            OR (@business_slab_min_amount LIKE '%.%' AND LEN(@business_slab_min_amount) - CHARINDEX('.', @business_slab_min_amount) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Business slab minimum amount must be a valid number with a maximum of 2 decimal places.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@business_slab_max_amount, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the business slab maximum amount.';
    END

    IF @ErrorMsg IS NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @business_slab_max_amount) IS NULL
            OR @business_slab_max_amount LIKE '%[^0-9.]%'
            OR @business_slab_max_amount LIKE '%.%.%'
            OR (@business_slab_max_amount LIKE '%.%' AND LEN(@business_slab_max_amount) - CHARINDEX('.', @business_slab_max_amount) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Business slab maximum amount must be a valid number with a maximum of 2 decimal places.';
    END

    IF @ErrorMsg IS NULL
       AND TRY_CONVERT(DECIMAL(18, 2), @business_slab_max_amount) <= TRY_CONVERT(DECIMAL(18, 2), @business_slab_min_amount)
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Business slab maximum amount must be greater than the minimum amount.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@slab_rate_percent, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the slab rate percentage.';
    END

    IF @ErrorMsg IS NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @slab_rate_percent) IS NULL
            OR @slab_rate_percent LIKE '%[^0-9.]%'
            OR @slab_rate_percent LIKE '%.%.%'
            OR (@slab_rate_percent LIKE '%.%' AND LEN(@slab_rate_percent) - CHARINDEX('.', @slab_rate_percent) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Slab rate percentage must be a valid number with a maximum of 2 decimal places.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@completion_bonus_percent, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the completion bonus percentage.';
    END

    IF @ErrorMsg IS NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @completion_bonus_percent) IS NULL
            OR @completion_bonus_percent LIKE '%[^0-9.]%'
            OR @completion_bonus_percent LIKE '%.%.%'
            OR (@completion_bonus_percent LIKE '%.%' AND LEN(@completion_bonus_percent) - CHARINDEX('.', @completion_bonus_percent) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Completion bonus percentage must be a valid number with a maximum of 2 decimal places.';
    END

    IF @ErrorMsg IS NULL AND @settlement_days IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the settlement days.';
    END

    IF @ErrorMsg IS NULL AND @settlement_days <= 0
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Settlement days must be a positive number.';
    END

    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(ISNULL(@max_payout_amount, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide the maximum payout amount.';
    END

    IF @ErrorMsg IS NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @max_payout_amount) IS NULL
            OR @max_payout_amount LIKE '%[^0-9.]%'
            OR @max_payout_amount LIKE '%.%.%'
            OR (@max_payout_amount LIKE '%.%' AND LEN(@max_payout_amount) - CHARINDEX('.', @max_payout_amount) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Maximum payout amount must be a valid number with a maximum of 2 decimal places.';
    END

    -- ---------------------------------------------------------------
    -- 2. Session validation (HTTP 401)
    -- ---------------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        SELECT @adminid = admin_id
        FROM   Payo_Admin_Sessions WITH (NOLOCK)
        WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_token
          AND  is_active  = 'A'
          AND  expires_at > GETDATE();

        IF @adminid IS NULL
        BEGIN
            SET @StatusCode = 401;   -- 401 Unauthorized: token invalid/expired
            SET @ErrorMsg   = 'Session expired. Please login again.';
        END
    END

    -- ---------------------------------------------------------------
    -- 3. Role / authorization validation (HTTP 403)
    -- ---------------------------------------------------------------
    IF @ErrorMsg IS NULL
       AND NOT EXISTS (SELECT 1 FROM Payo_Admins WITH (NOLOCK)
                        WHERE admin_id = @adminid AND role_id = 1 AND isActive = 'A')
    BEGIN
        SET @StatusCode = 403;   -- 403 Forbidden: authenticated but not authorized
        SET @ErrorMsg   = 'Access denied. Only a super admin can perform this action.';
    END

    -- ---------------------------------------------------------------
    -- 4. Insert (only reached when every validation above has passed)
    -- ---------------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        SET @description = ISNULL(@eligibility_conditions, N'');
        SET @eligibility_conditions = JSON_OBJECT('description': @description);

        BEGIN TRY
            BEGIN TRANSACTION;

            SELECT @next_sequence_order = ISNULL(MAX(sequence_order), 0) + 1
            FROM   Payo_Reward_Milestones WITH (NOLOCK);

            SELECT TOP 1 @completion_bonus_base_amount =
                   CASE WHEN completion_bonus_base_amount IS NULL
                        THEN slab_max_amount
                        ELSE completion_bonus_base_amount
                   END
            FROM   Payo_Reward_Milestones WITH (NOLOCK)
            ORDER BY milestone_id DESC;

            INSERT INTO Payo_Reward_Milestones WITH (ROWLOCK)
            (
                sequence_order,
                milestone_amount,
                partner_level_name,
                slab_min_amount,
                slab_max_amount,
                slab_rate_percent,
                completion_bonus_percent,
                completion_bonus_base_milestone_id,
                completion_bonus_base_amount,
                milestone_reward_type,
                milestone_reward_label,
                milestone_reward_value,
                currency_code,
                eligibility_conditions,
                settlement_period_days,
                max_payout_amount,
                is_active,
                created_on,
                created_by_admin_id,
                updated_on,
                updated_by_admin_id
            )
            VALUES
            (
                @next_sequence_order,
                @milestone_achieved_amount,
                @partner_level_name,
                @business_slab_min_amount,
                @business_slab_max_amount,
                @slab_rate_percent,
                @completion_bonus_percent,
                @completion_bonus_after_milestone_id,
                @completion_bonus_base_amount,
                @reward_type,
                CONCAT(@reward_type, ' - ', @reward_value),   -- FIX: was duplicating reward_value twice
                @reward_value,
                207,                                          -- TODO: magic number, see schema notes above
                @eligibility_conditions,
                @settlement_days,
                @max_payout_amount,
                'A',
                GETDATE(),
                @adminid,
                NULL,                                         -- FIX: was CAST(0 AS DATETIME) ('1900-01-01')
                @adminid
            );

            SET @new_milestone_id = SCOPE_IDENTITY();

            COMMIT TRANSACTION;

            SET @StatusCode = 201;   -- 201 Created
            SET @ErrorMsg   = 'Reward milestone created successfully.';
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0
                ROLLBACK TRANSACTION;

            SET @StatusCode = 500;  -- 500 Internal Server Error
            -- Generic message returned to the caller; log ERROR_MESSAGE()/ERROR_LINE()
            -- to a server-side error log table here if one is available.
            SET @ErrorMsg   = 'An unexpected error occurred while creating the reward milestone.';
        END CATCH
    END

    -- ---------------------------------------------------------------
    -- 5. Single JSON response for every outcome (success or error)
    -- ---------------------------------------------------------------
    SELECT JSON_OBJECT(
               'status_code' : @StatusCode,
               'status'      : CASE WHEN @StatusCode BETWEEN 200 AND 299 THEN 'success' ELSE 'error' END,
               'message'     : @ErrorMsg,
               'data'        : CASE WHEN @StatusCode = 201
                                     THEN JSON_OBJECT('milestone_id': @new_milestone_id, 'sequence_order': @next_sequence_order)
                                     ELSE NULL
                                END
               ABSENT ON NULL
           ) AS response;
END
GO
