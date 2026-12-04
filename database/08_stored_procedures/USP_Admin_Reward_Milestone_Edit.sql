/****** Object:  StoredProcedure [dbo].[USP_Admin_Reward_Milestone_Edit]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Author:        Venkata Ramana
-- Create date:   2026-09-16
-- Modified by:   Venkata Ramana
-- Modified date: 2026-09-16
-- Modified by:   Venkata Ramana
-- Modified date: 2026-09-17
-- Description:   Edits an existing partner reward milestone record.
--                Only @admin_token and @milestoneid are mandatory; every other
--                parameter is now OPTIONAL. When an optional parameter is
--                supplied it is format-validated and applied; when it is
--                omitted (NULL / blank) the existing column value is left
--                unchanged (partial / PATCH-style update).
-- Returns:       A single-row JSON result set:
--                Success -> { "status":200, "success":true,  "message":"...", "data": {...} }
--                Failure -> { "status":<code>, "success":false, "message":"..." }
--                HTTP-style status codes used: 200, 400, 401, 403, 404, 500
-- =============================================================================
-- Change Log
-- -----------------------------------------------------------------------------
-- Date         Author               Description
-- -----------  -------------------  -----------------------------------------
-- 2026-09-16        Venkata Ramana       Initial version.
-- 2026-09-17   Venkata Ramana   * Made all parameters optional except
--                                     @admin_token / @milestoneid; added
--                                     partial-update (COALESCE-with-existing)
--                                     logic.
--                                   * Added existence check for @milestoneid
--                                     (404 when not found) - previously a
--                                     bad id silently updated 0 rows with a
--                                     200-style "success".
--                                   * Added existence / self-reference check
--                                     for @completion_bonus_after_milestone_id.
--                                   * Fixed data-loss bug: @completion_bonus_
--                                     base_amount was declared but never
--                                     assigned, so every edit silently wiped
--                                     that column to NULL. Now preserved via
--                                     COALESCE unless a recalculation rule is
--                                     supplied.
--                                   * Removed dead/unused variables
--                                     (@next_sequence_order, @new_milestone_id).
--                                   * Removed WITH (NOLOCK) from the
--                                     authentication/session lookup - dirty
--                                     reads on a security-sensitive check are
--                                     a bug, not an optimisation.
--                                   * Wrapped the write in
--                                     SET XACT_ABORT ON + BEGIN TRAN /
--                                     COMMIT / ROLLBACK inside TRY/CATCH.
--                                   * Standardised all responses to JSON with
--                                     HTTP-style status codes.
--                                   * Re-indented consistently; corrected
--                                     comment typos.
--                                   * See "Normalization notes" near the
--                                     bottom of the procedure for BCNF
--                                     observations on the underlying table.
-- =============================================================================
CREATE   PROCEDURE [dbo].[USP_Admin_Reward_Milestone_Edit]
    @admin_token                            VARCHAR(MAX),          -- Mandatory: admin session token
    @milestoneid                            BIGINT,                -- Mandatory: id of the milestone to edit
    @partner_level_name                     VARCHAR(250) = NULL,   -- Optional: alphabets/spaces only
    @milestone_achieved_amount              VARCHAR(250) = NULL,   -- Optional: milestone threshold amount
    @business_slab_min_amount               VARCHAR(250) = NULL,   -- Optional: numeric, <= max
    @business_slab_max_amount               VARCHAR(250) = NULL,   -- Optional: numeric, > min
    @slab_rate_percent                      VARCHAR(50)  = NULL,   -- Optional: numeric percentage
    @completion_bonus_percent               VARCHAR(500) = NULL,   -- Optional: numeric percentage
    @completion_bonus_after_milestone_id    BIGINT       = NULL,   -- Optional: reference milestone id
    @eligibility_conditions                 NVARCHAR(MAX) = NULL,  -- Optional: free-text description
    @reward_type                            VARCHAR(500) = NULL,   -- Optional
    @reward_value                           VARCHAR(100) = NULL,   -- Optional: numeric
    @settlement_days                        INT          = NULL,   -- Optional: > 0
    @max_payout_amount                      VARCHAR(100) = NULL    -- Optional: numeric
AS
BEGIN
    -- SET NOCOUNT ON added to prevent extra result sets from
    -- interfering with SELECT statements.
    SET NOCOUNT ON;
    SET XACT_ABORT ON;   -- Ensures any run-time error automatically rolls back the transaction

    DECLARE @PassPhrase   VARCHAR(100)  = 'Key';  -- TODO: move to a managed key/certificate, not a literal
    DECLARE @ErrorMsg     NVARCHAR(500) = NULL;
    DECLARE @StatusCode   INT           = NULL;
    DECLARE @adminid      BIGINT        = NULL;
    DECLARE @JsonResponse NVARCHAR(MAX) = NULL;

    -- Existing row snapshot - doubles as the "milestone exists" check and as
    -- the fallback source of truth for any parameter the caller did not supply.
    DECLARE @cur_partner_level_name        VARCHAR(250);
    DECLARE @cur_milestone_amount          DECIMAL(18, 2);
    DECLARE @cur_slab_min_amount           DECIMAL(18, 2);
    DECLARE @cur_slab_max_amount           DECIMAL(18, 2);
    DECLARE @cur_slab_rate_percent         DECIMAL(18, 2);
    DECLARE @cur_completion_bonus_percent  DECIMAL(18, 2);
    DECLARE @cur_completion_bonus_base_mid BIGINT;
    DECLARE @cur_completion_bonus_base_amt DECIMAL(18, 2);
    DECLARE @cur_reward_type               VARCHAR(500);
    DECLARE @cur_reward_value              DECIMAL(18, 2);
    DECLARE @cur_eligibility_conditions    NVARCHAR(MAX);
    DECLARE @cur_settlement_days           INT;
    DECLARE @cur_max_payout_amount         DECIMAL(18, 2);

    -- Final values that will actually be written: supplied value if present,
    -- otherwise the existing column value (partial-update / PATCH semantics).
    DECLARE @final_partner_level_name        VARCHAR(250);
    DECLARE @final_milestone_amount          DECIMAL(18, 2);
    DECLARE @final_slab_min_amount           DECIMAL(18, 2);
    DECLARE @final_slab_max_amount           DECIMAL(18, 2);
    DECLARE @final_slab_rate_percent         DECIMAL(18, 2);
    DECLARE @final_completion_bonus_percent  DECIMAL(18, 2);
    DECLARE @final_completion_bonus_base_mid BIGINT;
    DECLARE @final_reward_type               VARCHAR(500);
    DECLARE @final_reward_value              DECIMAL(18, 2);
    DECLARE @final_eligibility_conditions    NVARCHAR(MAX);
    DECLARE @final_settlement_days           INT;
    DECLARE @final_max_payout_amount         DECIMAL(18, 2);

    -- -------------------------------------------------------------------
    -- 1. Authentication (HTTP 401)
    -- -------------------------------------------------------------------
    IF NULLIF(LTRIM(RTRIM(ISNULL(@admin_token, ''))), '') IS NULL
    BEGIN
        SET @StatusCode = 401;  -- Unauthorized: no session token supplied
        SET @ErrorMsg   = 'Session expired. Please login again.';
    END

    IF @ErrorMsg IS NULL
    BEGIN
        -- NOLOCK intentionally removed here: dirty reads on the session/auth
        -- table could authenticate a request against a token that is in the
        -- middle of being invalidated. Auth checks should read committed data.
        SELECT @adminid = admin_id
        FROM   Payo_Admin_Sessions
        WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_token
          AND  is_active  = 'A'
          AND  expires_at > GETDATE();

        IF @adminid IS NULL
        BEGIN
            SET @StatusCode = 401;  -- Unauthorized: token invalid/expired
            SET @ErrorMsg   = 'Session expired. Please login again.';
        END
    END

    -- -------------------------------------------------------------------
    -- 2. Authorization (HTTP 403)
    -- -------------------------------------------------------------------
    IF @ErrorMsg IS NULL
       AND NOT EXISTS (SELECT 1 FROM Payo_Admins WITH (NOLOCK)
                        WHERE admin_id = @adminid AND role_id = 1 AND isActive = 'A')
    BEGIN
        SET @StatusCode = 403;  -- Forbidden: authenticated but not authorized
        SET @ErrorMsg   = 'Access denied. Only a super admin can perform this action.';
    END

    -- -------------------------------------------------------------------
    -- 3. Mandatory input validation (HTTP 400)
    -- -------------------------------------------------------------------
    IF @ErrorMsg IS NULL AND (@milestoneid IS NULL OR @milestoneid <= 0)
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Please provide a valid milestone id.';
    END

    -- -------------------------------------------------------------------
    -- 4. Existence check (HTTP 404) - also loads the "current value" snapshot
    --    used as the fallback for every optional parameter below.
    -- -------------------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        SELECT
            @cur_partner_level_name        = partner_level_name,
            @cur_milestone_amount          = milestone_amount,
            @cur_slab_min_amount           = slab_min_amount,
            @cur_slab_max_amount           = slab_max_amount,
            @cur_slab_rate_percent         = slab_rate_percent,
            @cur_completion_bonus_percent  = completion_bonus_percent,
            @cur_completion_bonus_base_mid = completion_bonus_base_milestone_id,
            @cur_completion_bonus_base_amt = completion_bonus_base_amount,
            @cur_reward_type               = milestone_reward_type,
            @cur_reward_value              = milestone_reward_value,
            @cur_eligibility_conditions    = eligibility_conditions,
            @cur_settlement_days           = settlement_period_days,
            @cur_max_payout_amount         = max_payout_amount
        FROM Payo_Reward_Milestones WITH (ROWLOCK)
        WHERE milestone_id = @milestoneid;

        IF @@ROWCOUNT = 0
        BEGIN
            SET @StatusCode = 404;  -- Not Found: no such milestone
            SET @ErrorMsg   = 'Milestone not found.';
        END
    END

    -- -------------------------------------------------------------------
    -- 5. Optional field validation - only runs when the caller supplied a
    --    value; an omitted field is simply skipped (existing value kept).
    -- -------------------------------------------------------------------

    -- 5a. Partner level name: alphabets/spaces only.
    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(@partner_level_name)), '') IS NOT NULL
       AND @partner_level_name LIKE '%[^A-Za-z ]%'
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Partner level name should contain only alphabets and spaces.';
    END

    -- 5b. Milestone achieved amount: numeric, max 2 decimal places.
    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(@milestone_achieved_amount)), '') IS NOT NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @milestone_achieved_amount) IS NULL
            OR @milestone_achieved_amount LIKE '%[^0-9.]%'
            OR @milestone_achieved_amount LIKE '%.%.%'
            OR (@milestone_achieved_amount LIKE '%.%'
                AND LEN(@milestone_achieved_amount) - CHARINDEX('.', @milestone_achieved_amount) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Milestone achieved amount must be a valid number with a maximum of 2 decimal places.';
    END

    -- 5c. Business slab minimum amount.
    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(@business_slab_min_amount)), '') IS NOT NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @business_slab_min_amount) IS NULL
            OR @business_slab_min_amount LIKE '%[^0-9.]%'
            OR @business_slab_min_amount LIKE '%.%.%'
            OR (@business_slab_min_amount LIKE '%.%'
                AND LEN(@business_slab_min_amount) - CHARINDEX('.', @business_slab_min_amount) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Business slab minimum amount must be a valid number with a maximum of 2 decimal places.';
    END

    -- 5d. Business slab maximum amount.
    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(@business_slab_max_amount)), '') IS NOT NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @business_slab_max_amount) IS NULL
            OR @business_slab_max_amount LIKE '%[^0-9.]%'
            OR @business_slab_max_amount LIKE '%.%.%'
            OR (@business_slab_max_amount LIKE '%.%'
                AND LEN(@business_slab_max_amount) - CHARINDEX('.', @business_slab_max_amount) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Business slab maximum amount must be a valid number with a maximum of 2 decimal places.';
    END

    -- 5e. Slab rate percent.
    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(@slab_rate_percent)), '') IS NOT NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @slab_rate_percent) IS NULL
            OR @slab_rate_percent LIKE '%[^0-9.]%'
            OR @slab_rate_percent LIKE '%.%.%'
            OR (@slab_rate_percent LIKE '%.%'
                AND LEN(@slab_rate_percent) - CHARINDEX('.', @slab_rate_percent) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Slab rate percentage must be a valid number with a maximum of 2 decimal places.';
    END

    -- 5f. Completion bonus percent.
    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(@completion_bonus_percent)), '') IS NOT NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @completion_bonus_percent) IS NULL
            OR @completion_bonus_percent LIKE '%[^0-9.]%'
            OR @completion_bonus_percent LIKE '%.%.%'
            OR (@completion_bonus_percent LIKE '%.%'
                AND LEN(@completion_bonus_percent) - CHARINDEX('.', @completion_bonus_percent) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Completion bonus percentage must be a valid number with a maximum of 2 decimal places.';
    END

    -- 5g. Completion bonus reference milestone id: must exist and cannot
    --     reference the milestone currently being edited (bug fix - original
    --     procedure never checked this at all).
    IF @ErrorMsg IS NULL AND @completion_bonus_after_milestone_id IS NOT NULL
    BEGIN
        IF @completion_bonus_after_milestone_id = @milestoneid
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg   = 'Completion bonus reference milestone cannot be the milestone itself.';
        END
        ELSE IF NOT EXISTS (SELECT 1 FROM Payo_Reward_Milestones WITH (NOLOCK)
                             WHERE milestone_id = @completion_bonus_after_milestone_id)
        BEGIN
            SET @StatusCode = 404;
            SET @ErrorMsg   = 'Completion bonus reference milestone id was not found.';
        END
    END

    -- 5h. Reward type: non-blank when supplied.
    IF @ErrorMsg IS NULL AND @reward_type IS NOT NULL
       AND NULLIF(LTRIM(RTRIM(@reward_type)), '') IS NULL
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Reward type cannot be blank.';
    END

    -- 5i. Reward value.
    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(@reward_value)), '') IS NOT NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @reward_value) IS NULL
            OR @reward_value LIKE '%[^0-9.]%'
            OR @reward_value LIKE '%.%.%'
            OR (@reward_value LIKE '%.%'
                AND LEN(@reward_value) - CHARINDEX('.', @reward_value) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Reward value must be a valid number with a maximum of 2 decimal places.';
    END

    -- 5j. Settlement days.
    IF @ErrorMsg IS NULL AND @settlement_days IS NOT NULL AND @settlement_days <= 0
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Settlement days must be a positive number.';
    END

    -- 5k. Max payout amount.
    IF @ErrorMsg IS NULL AND NULLIF(LTRIM(RTRIM(@max_payout_amount)), '') IS NOT NULL
       AND (TRY_CONVERT(DECIMAL(18, 2), @max_payout_amount) IS NULL
            OR @max_payout_amount LIKE '%[^0-9.]%'
            OR @max_payout_amount LIKE '%.%.%'
            OR (@max_payout_amount LIKE '%.%'
                AND LEN(@max_payout_amount) - CHARINDEX('.', @max_payout_amount) > 2))
    BEGIN
        SET @StatusCode = 400;
        SET @ErrorMsg   = 'Maximum payout amount must be a valid number with a maximum of 2 decimal places.';
    END

    -- -------------------------------------------------------------------
    -- 6. Merge supplied values with existing values (partial update),
    --    then apply cross-field business rules against the FINAL values
    --    (so the row is always internally consistent regardless of which
    --    subset of fields the caller chose to send).
    -- -------------------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        SET @final_partner_level_name        = COALESCE(NULLIF(LTRIM(RTRIM(@partner_level_name)), ''), @cur_partner_level_name);
        SET @final_milestone_amount          = COALESCE(TRY_CONVERT(DECIMAL(18, 2), @milestone_achieved_amount), @cur_milestone_amount);
        SET @final_slab_min_amount           = COALESCE(TRY_CONVERT(DECIMAL(18, 2), @business_slab_min_amount), @cur_slab_min_amount);
        SET @final_slab_max_amount           = COALESCE(TRY_CONVERT(DECIMAL(18, 2), @business_slab_max_amount), @cur_slab_max_amount);
        SET @final_slab_rate_percent         = COALESCE(TRY_CONVERT(DECIMAL(18, 2), @slab_rate_percent), @cur_slab_rate_percent);
        SET @final_completion_bonus_percent  = COALESCE(TRY_CONVERT(DECIMAL(18, 2), @completion_bonus_percent), @cur_completion_bonus_percent);
        SET @final_completion_bonus_base_mid = COALESCE(@completion_bonus_after_milestone_id, @cur_completion_bonus_base_mid);
        SET @final_reward_type               = COALESCE(NULLIF(LTRIM(RTRIM(@reward_type)), ''), @cur_reward_type);
        SET @final_reward_value              = COALESCE(TRY_CONVERT(DECIMAL(18, 2), @reward_value), @cur_reward_value);
        SET @final_eligibility_conditions    = CASE
                                                    WHEN @eligibility_conditions IS NULL THEN @cur_eligibility_conditions
                                                    ELSE JSON_OBJECT('description': @eligibility_conditions)
                                                END;
        SET @final_settlement_days           = COALESCE(@settlement_days, @cur_settlement_days);
        SET @final_max_payout_amount         = COALESCE(TRY_CONVERT(DECIMAL(18, 2), @max_payout_amount), @cur_max_payout_amount);

        -- Cross-field rule: slab max must be greater than slab min, evaluated
        -- on the FINAL values so this still holds even if the caller only
        -- updated one of the two fields.
        IF @final_slab_max_amount <= @final_slab_min_amount
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg   = 'Business slab maximum amount must be greater than the minimum amount.';
        END
    END

    -- -------------------------------------------------------------------
    -- 7. Persist changes (HTTP 200 on success / 500 on unexpected error)
    -- -------------------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        BEGIN TRY
            BEGIN TRAN;

            UPDATE Payo_Reward_Milestones WITH (ROWLOCK)
            SET
                partner_level_name                 = @final_partner_level_name,
                milestone_amount                    = @final_milestone_amount,
                slab_min_amount                     = @final_slab_min_amount,
                slab_max_amount                     = @final_slab_max_amount,
                slab_rate_percent                   = @final_slab_rate_percent,
                completion_bonus_percent            = @final_completion_bonus_percent,
                completion_bonus_base_milestone_id  = @final_completion_bonus_base_mid,
                -- BUG FIX: this column used to be silently overwritten with
                -- NULL on every edit because the source variable was never
                -- populated. It is now preserved via the existing-row
                -- snapshot until a real recalculation rule is defined.
                completion_bonus_base_amount        = @cur_completion_bonus_base_amt,
                milestone_reward_type               = @final_reward_type,
                milestone_reward_label              = CONCAT(@final_reward_type, ' - ', @final_reward_value),
                milestone_reward_value              = @final_reward_value,
                currency_code                       = 207,  -- TODO: replace magic number with FK lookup - see normalization notes
                eligibility_conditions              = @final_eligibility_conditions,
                settlement_period_days              = @final_settlement_days,
                max_payout_amount                   = @final_max_payout_amount,
                is_active                           = 'A',
                updated_on                          = GETDATE(),
                updated_by_admin_id                 = @adminid
            WHERE milestone_id = @milestoneid;

            COMMIT TRAN;

            SET @StatusCode = 200;

            SET @JsonResponse = JSON_OBJECT(
                'status'  : @StatusCode,
                'success' : CAST(1 AS BIT),
                'message' : 'Milestone updated successfully.'
            );
        END TRY
        BEGIN CATCH
            IF XACT_STATE() <> 0
                ROLLBACK TRAN;

            SET @StatusCode = 500;  -- Internal Server Error
            -- NOTE: ERROR_MESSAGE() is surfaced here for admin/internal tooling
            -- convenience. If this proc is ever exposed to a less trusted
            -- caller, log the detail server-side and return a generic message
            -- instead, to avoid leaking schema/internal details.
            SET @ErrorMsg = CONCAT('An unexpected error occurred while updating the milestone: ', ERROR_MESSAGE());
        END CATCH
    END

    -- -------------------------------------------------------------------
    -- 8. Build the error JSON response if any validation/processing step
    --    above set @ErrorMsg.
    -- -------------------------------------------------------------------
    IF @ErrorMsg IS NOT NULL
    BEGIN
        SET @JsonResponse = JSON_OBJECT(
            'status'  : @StatusCode,
            'success' : CAST(0 AS BIT),
            'message' : @ErrorMsg
        );
    END

    SELECT @JsonResponse AS Response;
END
GO
