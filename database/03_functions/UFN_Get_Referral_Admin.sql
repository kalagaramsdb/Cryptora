/****** Object:  UserDefinedFunction [dbo].[UFN_Get_Referral_Admin]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

/* ============================================================
   UFN_Get_Referral_Admin
   ------------------------------------------------------------
   Scalar function that returns a single JSON string for the
   referral admin screen:

     - total_referrals              : total registration rows that
                                       have a non-null referrer
                                       (i.e. total "was referred by
                                       someone" events, across the
                                       whole system)
     - total_bonus_awarded          : sum of every bonus amount ever
                                       awarded, across all users
     - total_records                : how many rows/entries appear in
                                       referral_list below - i.e. the
                                       distinct count of users who
                                       have referred at least one
                                       other person
     - referral_list                : JSON array, one entry per user
                                       who has referred at least one
                                       other person, with:
                                         userid, full_name,
                                         referral_code, created_on,
                                         total_referrals (how many
                                         people that user referred),
                                         user_status,
                                         total_bonus_awarded (bonus
                                         earned by that user)

   USAGE:
     SELECT dbo.UFN_Get_Referral_Admin() AS ReferralAdminJson;
   ============================================================ */

CREATE FUNCTION [dbo].[UFN_Get_Referral_Admin] ()
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @Result NVARCHAR(MAX);

    SELECT @Result = (
        SELECT
            -- ----------------------------------------------------------
            -- Summary metrics.
            -- Each of these is computed with its own independent
            -- scalar subquery straight against the source tables,
            -- rather than being derived from referral_list below.
            -- This is intentional [NORMALIZATION]: it keeps each
            -- number as a single, independently-verifiable fact with
            -- no dependency on how referral_list happens to be
            -- shaped/filtered/ordered. If referral_list's query
            -- changes later, these totals can't silently drift out
            -- of sync with it.
            -- ----------------------------------------------------------

            -- Total "referred" events system-wide (every registration
            -- row that has a referrer).
            (
                SELECT COUNT(referred_by_userid)
                FROM dbo.Payo_Users_Registration WITH (NOLOCK)
                WHERE referred_by_userid IS NOT NULL
            ) AS total_referrals,

            -- Total bonus amount ever awarded, across every user.
            (
                SELECT ISNULL(SUM(awarded_amount), 0)
                FROM dbo.Payo_User_Bonus_Awards WITH (NOLOCK)
            ) AS total_bonus_awarded,

            -- Total number of records that will appear inside
            -- referral_list, i.e. how many distinct users have
            -- referred at least one other person. Useful for admin
            -- UI paging/summary counters without having to parse the
            -- JSON array client-side just to get its length.
            -- [ISNULL FIX] Wrapped in ISNULL(..., 0): FOR JSON PATH
            -- silently DROPS any property whose value is NULL rather
            -- than rendering it as `"total_records": null` - so on an
            -- empty data set this field would vanish from the JSON
            -- entirely instead of reading 0.
            ISNULL(
                (
                    SELECT COUNT(DISTINCT referred_by_userid)
                    FROM dbo.Payo_Users_Registration WITH (NOLOCK)
                    WHERE referred_by_userid IS NOT NULL
                ), 0
            ) AS total_records,

            -- ----------------------------------------------------------
            -- referral_list: one row per referrer.
            -- ----------------------------------------------------------
            JSON_QUERY((
                SELECT
                    --ref.userid,
                    ref.full_name,
                    ref.referral_code,
                    ref.created_on,

                    -- [BUG #2 FIX] Correlated scalar subquery instead
                    -- of INNER JOIN + COUNT(DISTINCT rr.userid).
                    -- The original joined Payo_Users_Registration to
                    -- itself (referrer -> each person they referred)
                    -- AND left-joined Payo_User_Bonus_Awards in the
                    -- same query. That's a classic SQL "fan trap":
                    -- for a referrer with, say, 3 referred users and
                    -- 2 bonus rows, the join produces 3 x 2 = 6 result
                    -- rows before aggregation, silently inflating both
                    -- sums. COUNT(DISTINCT rr.userid) happened to mask
                    -- the effect on total_referrals, but there was no
                    -- safe way to do the same for a SUM (see BUG #3).
                    -- A correlated subquery counts referred users
                    -- directly, with no fan-out possible.
                    (
                        SELECT COUNT(*)
                        FROM dbo.Payo_Users_Registration AS referred
                        WHERE referred.referred_by_userid = ref.userid
                    ) AS total_referrals,

                    CASE ref.isactive
                        WHEN 'A' THEN 'ACTIVE'
                        WHEN 'N' THEN 'INACTIVE'
                        WHEN 'B' THEN 'BLOCKED'
                        ELSE 'UNKNOWN'
                    END AS user_status,

                    -- [BUG #3 FIX - most important] The original used
                    -- SUM(DISTINCT b.awarded_amount) as a workaround
                    -- for the fan-out above. That is a genuine data
                    -- integrity bug: SUM(DISTINCT ...) collapses any
                    -- two bonus AWARDS that happen to share the same
                    -- AMOUNT into one, even though they are two
                    -- separate, legitimate awards. E.g. a user with
                    -- two separate $50 referral bonuses would be
                    -- reported as having earned $50 total instead of
                    -- $100 - silently understating real payouts on an
                    -- admin financial report. Replaced with a
                    -- correlated subquery that sums every bonus row
                    -- for that user directly, with no join fan-out and
                    -- no need for DISTINCT at all.
                    ISNULL(
                        (
                            SELECT SUM(bonus.awarded_amount)
                            FROM dbo.Payo_User_Bonus_Awards AS bonus
                            WHERE bonus.userid = ref.userid
                        ), 0
                    ) AS total_bonus_awarded

                FROM dbo.Payo_Users_Registration AS ref WITH (NOLOCK)
                -- Only include users who have actually referred someone
                -- (equivalent in effect to the original INNER JOIN, but
                -- without pulling in the duplicate rows that caused the
                -- fan-out above).
                WHERE EXISTS (
                    SELECT 1
                    FROM dbo.Payo_Users_Registration AS check_referred
                    WHERE check_referred.referred_by_userid = ref.userid
                )
                ORDER BY total_referrals DESC
                FOR JSON PATH
            )) AS referral_list

        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN @Result;
END
GO
