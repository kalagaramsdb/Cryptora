/****** Object:  UserDefinedFunction [dbo].[fn_GetUserKYCDocumentsJSON_Admin]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================================================
-- Function:    fn_GetUserKYCDocumentsJSON_Admin
--
-- Purpose:     Returns KYC document records (with a total count) as a single
--              JSON object, for use in the admin panel.
--                  - @userid = 0  -> returns KYC documents for ALL users,
--                    grouped by user.
--                  - @userid = <n> (n <> 0) -> returns KYC documents for
--                    that one user only (still shaped as a one-item
--                    "Records" array, for a consistent response contract
--                    with the "all users" case).
--
-- Parameters:  @userid INT - User ID to filter by. Pass 0 to fetch records
--                             for all users.
--
-- Returns:     NVARCHAR(MAX) JSON object shaped as:
--                  {
--                      "Total_Count": <int>,
--                      "Records": [
--                          {
--                              "userid": <int>,
--                              "name": <string>,
--                              "mobile": <string>,
--                              "email": <string>,
--                              "Status": {
--                                  "Under_Review": <int>,
--                                  "Approved": <int>,
--                                  "In_Progress": <int>,
--                                  "Rejected": <int>,
--                                  "Unknown": <int>
--                              },
--                              "Wallet_Address": <string>,
--                              "documents": [
--                                  { "KYC_doc_id": ..., "document_type": ..., ... },
--                                  ...
--                              ]
--                          },
--                          ...
--                      ]
--                  }
--
-- Fix history:  Branch 2 previously built @Data with a second, nested
--               "Total_Count / Records" wrapper INSIDE the per-user JSON
--               build. That inner SELECT projected two columns
--               (@TotalCount AS Total_Count, JSON_QUERY(...)) with no
--               terminating FOR JSON PATH, which is an invalid scalar
--               subquery ("Only one expression can be specified in the
--               select list..." / "Subquery returned more than 1 value").
--               Branch 2 now mirrors Branch 1: @Data holds only the array
--               of {userid, name, documents:[...]} objects. Total_Count
--               and Records are wrapped exactly once, after the IF/ELSE,
--               so both branches return an identically shaped payload.
--
-- Fix (2026-07-23): Branch 2's outer SELECT referenced r.mobile_country_code,
--               r.mobile, and r.email_address, but no alias "r" existed
--               anywhere in that branch's FROM/CROSS APPLY chain -- the
--               derived table there is aliased "u" and only carried
--               (userid, name). This raised "multi-part identifier ... could
--               not be bound" for all three columns. Fixed by pulling
--               mobile_country_code/mobile/email_address into the "u"
--               derived table via a LEFT JOIN to Payo_Users_Registration,
--               and referencing them off "u" in the outer SELECT. No other
--               behavior changed: Branch 1, the known @userid = '' bug, and
--               the shared fn_GetUserKYCDocumentDetails_Admin helper usage
--               are all unchanged.
--
-- Fix (2026-07-29a): Two null-safety gaps that could break parity with the
--               documented response shape:
--                 1) Branch 1's "name" column had no fallback (just
--                    r.full_name AS name), so a NULL full_name came back as
--                    JSON null instead of "N.A.". Branch 2 already did this
--                    correctly via ISNULL(r.full_name, 'N.A.'); Branch 1 now
--                    matches it via ISNULL(r.full_name, 'N.A.') AS name.
--                 2) "mobile" was built by concatenating
--                    mobile_country_code + DecryptByPassPhrase(...,mobile)
--                    directly. If a user has no mobile on file (mobile IS
--                    NULL), decrypting NULL yields NULL, and the "+"
--                    concatenation then collapses the whole mobile value to
--                    NULL instead of a graceful "N.A." (unlike the existing
--                    email logic, which already had this fallback). Both
--                    branches now wrap the mobile expression in a CASE that
--                    returns 'N.A.' when the source mobile column is NULL.
--               No other behavior changed: output shape/ordering, the known
--               @userid = '' bug, the shared
--               fn_GetUserKYCDocumentDetails_Admin helper usage, and all
--               other branch-specific logic are unchanged.
--
-- Fix (2026-07-29b): Two additions, both per-user, in both branches:
--                 1) @userid = '' replaced with @userid = 0. @userid is
--                    declared INT, so comparing it against '' forced an
--                    implicit conversion that raised a runtime error --
--                    that long-standing bug is now gone. Callers pass 0 to
--                    mean "all users".
--                 2) Added "Status" (an object of per-user document counts
--                    by status: Under_Review/Approved/In_Progress/Rejected/
--                    Unknown) and "Wallet_Address" (decrypted from
--                    Payo_Wallets.address). Status is aggregated directly
--                    off Payo_User_KYC_Documents.KYC_status_id (0/1/2/3 ->
--                    Under_Review/Approved/In_Progress/Rejected, anything
--                    else -> Unknown) rather than the helper function's
--                    text label, to avoid any string-matching mismatch.
--                    Wallet_Address takes the first matching row for that
--                    userid in Payo_Wallets (TOP 1) and falls back to
--                    'N.A.' if none exists. Both are wired in via
--                    CROSS APPLY, same pattern as the existing "documents"
--                    CROSS APPLY, so a user with zero KYC documents/no
--                    wallet still gets zero-filled counts / 'N.A.' instead
--                    of the whole row disappearing or nulling out.
--               No other behavior changed: output ordering elsewhere,
--               null-safety fixes above, and the shared
--               fn_GetUserKYCDocumentDetails_Admin helper usage are all
--               unchanged.
--
-- Fix (2026-07-29c): walletAddr was wired in via CROSS APPLY. Unlike the
--               docs/statusCounts applies (which are wrapped in
--               FOR JSON PATH and therefore always return exactly one row,
--               even when there's nothing to aggregate), the wallet lookup
--               is a plain correlated subquery. For any userid with no row
--               in Payo_Wallets, CROSS APPLY returned zero rows and
--               (behaving like an inner join) silently dropped that user's
--               entire outer row -- Total_Count stayed correct but Records
--               came back empty/short. Changed to OUTER APPLY in both
--               branches so a missing wallet just leaves wallet_address as
--               NULL, which the existing ISNULL(..., 'N.A.') already
--               handles. No other behavior changed.
--
-- Normalization: The per-document projection (status label, expiry-date
--               formatting, rejection-reason default, country lookup, etc.)
--               used to be copy-pasted identically into both branches
--               below. That's a functional dependency (KYC_doc_id -> the
--               rest of the document's formatted attributes) maintained in
--               two places at once -- the query-level equivalent of a BCNF
--               violation, where a determinant's dependent attributes
--               aren't stored/defined in a single, unambiguous place. That
--               logic now lives in exactly one place, the inline
--               table-valued function [dbo].[fn_GetUserKYCDocumentDetails_Admin],
--               and both branches below just APPLY into it and re-wrap the
--               result as JSON. No behavioral change: output shape, the
--               known @userid = '' bug, and the branch-specific "name"/
--               "mobile"/"email" logic are all unchanged.
-- =============================================================================
CREATE FUNCTION [dbo].[fn_GetUserKYCDocumentsJSON_Admin]
(
    @userid INT = 0
)
RETURNS NVARCHAR(MAX)
AS
BEGIN

    DECLARE @Result     NVARCHAR(MAX);
    DECLARE @TotalCount INT;
    DECLARE @Data       NVARCHAR(MAX);
    declare @kycdate nvarchar(max)
    DECLARE @PassPhrase   VARCHAR(100) = 'Key';

    ----------------------------------------------------------------------
    -- Branch 1: @userid = 0 -> all users, each with their documents
    ----------------------------------------------------------------------
    IF @userid = 0
    BEGIN

        -- Total KYC document count across all users
        SELECT @TotalCount = COUNT(*)
        FROM Payo_User_KYC_Documents k WITH (NOLOCK);

        -- Array of { userid, name, mobile, email, Status, Wallet_Address,
        -- documents: [...] } for every user who has at least one KYC
        -- document. Document rows come from the shared
        -- fn_GetUserKYCDocumentDetails_Admin(r.userid) helper via
        -- CROSS APPLY, then get re-wrapped as a JSON array here.
        SELECT @Data = (
            SELECT
                r.userid,
                ISNULL(r.full_name, 'N.A.') AS name,

                CASE
                    WHEN r.mobile IS NULL THEN 'N.A.'
                    ELSE ISNULL(r.mobile_country_code, '') + CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, r.mobile))
                END AS mobile,

              case when CONVERT(VARCHAR(max), DecryptByPassPhrase(@PassPhrase, r.email_address)) <> 'N.A.'
              then CONVERT(VARCHAR(max), DecryptByPassPhrase(@PassPhrase, r.email_address)) 
              else 'Email Not Provided' end as email,

                -- Per-user document status counts, as a nested JSON object
                JSON_QUERY(statusCounts.status_json) AS Status,

                -- Decrypted wallet address for this user (first match)
                ISNULL(walletAddr.wallet_address, 'N.A.') AS Wallet_Address,

                -- This user's KYC documents, as a nested JSON array
                JSON_QUERY(ISNULL(docs.documents_json, '[]')) AS documents

            FROM Payo_Users_Registration r WITH (NOLOCK)
            CROSS APPLY (
                SELECT *
                FROM dbo.fn_GetUserKYCDocumentDetails_Admin(r.userid)
                FOR JSON PATH
            ) AS docs(documents_json)
            CROSS APPLY (
                SELECT
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id = 0 THEN 1 ELSE 0 END), 0) AS Under_Review,
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id = 1 THEN 1 ELSE 0 END), 0) AS Approved,
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id = 2 THEN 1 ELSE 0 END), 0) AS In_Progress,
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id = 3 THEN 1 ELSE 0 END), 0) AS Rejected,
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id NOT IN (0,1,2,3) THEN 1 ELSE 0 END), 0) AS Unknown
                FROM Payo_User_KYC_Documents k2 WITH (NOLOCK)
                WHERE k2.userid = r.userid
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS statusCounts(status_json)
            OUTER APPLY (
                SELECT TOP 1
                    CONVERT(VARCHAR(30), DecryptByPassPhrase(@PassPhrase, w.address)) AS wallet_address
                FROM Payo_Wallets w WITH (NOLOCK)
                WHERE w.userid = r.userid
            ) AS walletAddr(wallet_address)
            WHERE EXISTS (
                SELECT 1
                FROM Payo_User_KYC_Documents k WITH (NOLOCK)
                WHERE k.userid = r.userid
            )
            FOR JSON PATH
        );

    END
    ELSE
    BEGIN

        ------------------------------------------------------------------
        -- Branch 2: @userid <> 0 -> documents for that one user only
        ------------------------------------------------------------------

        -- Total KYC document count for this user
        SELECT @TotalCount = COUNT(*)
        FROM Payo_User_KYC_Documents k WITH (NOLOCK)
        WHERE k.userid = @userid;

        -- Array of { userid, name, mobile, email, Status, Wallet_Address,
        -- documents: [...] } for this one user (structurally identical to
        -- Branch 1's @Data -- no extra Total_Count/Records nesting here;
        -- that happens once, below). Document rows come from the same
        -- shared helper function used by Branch 1, via CROSS APPLY.
        SELECT @Data = (
            SELECT
                u.userid,
                u.name,

                CASE
                    WHEN u.mobile IS NULL THEN 'N.A.'
                    ELSE ISNULL(u.mobile_country_code, '') + CONVERT(VARCHAR(20), DecryptByPassPhrase(@PassPhrase, u.mobile))
                END AS mobile,

              case when CONVERT(VARCHAR(max), DecryptByPassPhrase(@PassPhrase, u.email_address)) <> 'N.A.'
              then CONVERT(VARCHAR(max), DecryptByPassPhrase(@PassPhrase, u.email_address)) 
              else 'Email Not Provided' end as email,

                -- Per-user document status counts, as a nested JSON object
                JSON_QUERY(statusCounts.status_json) AS Status,

                -- Decrypted wallet address for this user (first match)
                ISNULL(walletAddr.wallet_address, 'N.A.') AS Wallet_Address,

                -- This user's KYC documents, as a nested JSON array
                JSON_QUERY(ISNULL(docs.documents_json, '[]')) AS documents

            FROM (
                -- One row per user (just @userid here, but shaped the same
                -- way as Branch 1 for consistency); name falls back to
                -- 'N.A.' if no registration record is found. Registration
                -- fields (mobile_country_code/mobile/email_address) are
                -- pulled in here via LEFT JOIN so the outer SELECT above
                -- has them available as u.*.
                SELECT DISTINCT
                    k.userid,
                    ISNULL(r.full_name, 'N.A.') AS name,
                    r.mobile_country_code,
                    r.mobile,
                    r.email_address
                FROM Payo_User_KYC_Documents k WITH (NOLOCK)
                LEFT JOIN Payo_Users_Registration r WITH (NOLOCK)
                    ON r.userid = k.userid
                WHERE k.userid = @userid
            ) u
            CROSS APPLY (
                SELECT *
                FROM dbo.fn_GetUserKYCDocumentDetails_Admin(u.userid)
                FOR JSON PATH
            ) AS docs(documents_json)
            CROSS APPLY (
                SELECT
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id = 0 THEN 1 ELSE 0 END), 0) AS Under_Review,
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id = 1 THEN 1 ELSE 0 END), 0) AS Approved,
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id = 2 THEN 1 ELSE 0 END), 0) AS In_Progress,
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id = 3 THEN 1 ELSE 0 END), 0) AS Rejected,
                    ISNULL(SUM(CASE WHEN k2.KYC_status_id NOT IN (0,1,2,3) THEN 1 ELSE 0 END), 0) AS Unknown
                FROM Payo_User_KYC_Documents k2 WITH (NOLOCK)
                WHERE k2.userid = u.userid
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS statusCounts(status_json)
            OUTER APPLY (
                SELECT TOP 1
                    CONVERT(VARCHAR(30), DecryptByPassPhrase(@PassPhrase, w.address)) AS wallet_address
                FROM Payo_Wallets w WITH (NOLOCK)
                WHERE w.userid = u.userid
            ) AS walletAddr(wallet_address)
            FOR JSON PATH
        );

    END

    -- Single wrap point for BOTH branches: { Total_Count, Records: [...] }
    SELECT @Result = (
        SELECT
            @TotalCount AS Total_Count,
            JSON_QUERY(ISNULL(@Data, '[]')) AS Records
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN @Result;

END;
GO
