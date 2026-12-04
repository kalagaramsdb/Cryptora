/****** Object:  UserDefinedFunction [dbo].[fn_GetUserKYCDocumentsJSON]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================================================
-- Function:    fn_GetUserKYCDocumentsJSON
-- Purpose:     Returns a single user's KYC document records as a JSON object.
--              Lighter-weight than fn_GetUserKYCDocumentsJSON_Admin — no
--              name/country admin filters, no pagination. Intended for
--              user-facing (non-admin) consumption.
--
-- Special handling:
--              The columns front_image_url and back_end_image_url are stored
--              as legacy TEXT columns, and historically contain a MIX of two
--              possible value types per row:
--                  1) A base64-encoded image string
--                  2) A plain URL / file path pointing to stored image
--              This function inspects each value at read time and returns a
--              structured object that tells the caller which type it got,
--              instead of assuming one format for all rows.
--
--              NOTE: TEXT is a deprecated SQL Server type that does not
--              support LEN(), PATINDEX(), or LEFT() directly. Every usage of
--              these columns first goes through CONVERT(VARCHAR(MAX), ...)
--              to avoid "Argument data type text is invalid" errors (Msg 8116).
--
-- Parameters:  @userid  INT  - User ID to fetch KYC documents for.
--
-- Returns:     NVARCHAR(MAX) - JSON object shaped as:
--                  {
--                      "Total_Count": <int>,
--                      "Records": [
--                          {
--                              "KYC_doc_id": <int>,
--                              "userid": <int>,
--                              "name": <string>,
--                              "document_type": <string>,
--                              "Document_Number": <string>,
--                              "issuing_country": <string>,
--                              "Country": <string>,
--                              "front_image_url": {
--                                  "encoding": "base64" | "url",
--                                  "content_type": "image"   -- only when base64
--                                  "encoded_length": <int>   -- only when base64
--                                  "data": <string>
--                              },
--                              "back_end_image_url": { ...same shape as above... },
--                              "selfie_url": <string>,
--                              "status": <string>,
--                              "Expiry_Date": <string>,
--                              "Rejection_Reason": <string>,
--                              "submitted_on": <datetime>,
--                              "Updated_On": <string>
--                          },
--                          ...
--                      ]
--                  }
-- =============================================================================
CREATE FUNCTION [dbo].[fn_GetUserKYCDocumentsJSON]
(
    @userid INT
)
RETURNS NVARCHAR(MAX)
AS
BEGIN

    -- Final JSON string returned to the caller
    DECLARE @Result NVARCHAR(MAX);

    -- Total number of KYC document rows for this user (returned alongside the array
    -- so the caller doesn't have to count array elements client-side)
    DECLARE @TotalCount INT;

    -- Holds the intermediate JSON array of document records, before it gets
    -- wrapped together with @TotalCount into the final @Result object
    DECLARE @Data       NVARCHAR(MAX);

    -- -------------------------------------------------------------------
    -- STEP 1: Get the total row count for this user up front.
    -- Done as a separate query (rather than COUNT(*) OVER()) to keep the
    -- main FOR JSON query simple and to avoid pulling window function
    -- overhead into every row.
    -- -------------------------------------------------------------------
    SELECT
            @TotalCount = COUNT(*)
        FROM Payo_User_KYC_Documents k WITH (NOLOCK)
        WHERE k.userid = @userid;

    -- -------------------------------------------------------------------
    -- STEP 2: Build the JSON array of KYC document records for this user.
    -- -------------------------------------------------------------------
    SELECT @Data = (
            SELECT
                k.KYC_doc_id,
                k.userid,

                -- Resolve the user's full name from the registration table.
                -- Wrapped in a CASE/IS NOT NULL check purely to mirror the
                -- original function's defensive style; userid is NOT NULL
                -- by parameter contract, so this is effectively always true.
                CASE
                    WHEN k.userid IS NOT NULL THEN
                        (SELECT r.full_name
                         FROM Payo_Users_Registration r WITH (NOLOCK)
                         WHERE r.userid = k.userid)
                END AS name,

                k.document_type,

                -- Some legacy rows store 'N.A.' instead of NULL/0 for a
                -- missing document number. Normalize that to '0' so
                -- downstream consumers only need to check for a numeric-ish
                -- string, not a special sentinel value.
                CASE
                    WHEN k.document_number = 'N.A.' THEN '0'
                    ELSE k.document_number
                END AS Document_Number,

                k.issuing_country,

                -- Resolve the human-readable country name from the
                -- short code, unless the short code itself is the
                -- 'N.A.' sentinel (i.e. no country was ever recorded).
                CASE
                    WHEN k.issuing_country <> 'N.A.' THEN
                        (SELECT c.country_name
                         FROM Payo_Country_List c
                         WHERE c.country_short_code = k.issuing_country)
                END AS Country,

                -- =========================================================
                -- FRONT IMAGE FIELD
                -- Returns a nested JSON object rather than a raw string so
                -- the caller can programmatically tell whether "data"
                -- is a base64 blob or a plain URL, without re-running
                -- detection logic on the client side.
                --
                -- JSON_QUERY() is required here because the inner
                -- (SELECT ... FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) produces
                -- a JSON *string*; without JSON_QUERY() wrapping it, the
                -- outer FOR JSON PATH would escape it as text instead of
                -- embedding it as a nested object.
                -- =========================================================
                JSON_QUERY(
                    CASE
                        -- Branch A: value passed the base64 heuristic check
                        -- (see fchk CROSS APPLY below) -> return a detailed
                        -- object describing the encoded payload.
                        WHEN fchk.IsBase64 = 1 THEN
                            (SELECT
                                'base64' AS encoding,
                                'image'  AS content_type,
                                fchk.StrLen AS encoded_length,   -- length of the base64 string, useful for client-side buffer sizing / sanity checks
                                CONVERT(VARCHAR(MAX), k.front_image_url) AS data
                             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
                        -- Branch B: not base64 -> treat as a plain URL/path
                        -- and return it as-is, with no encoded_length /
                        -- content_type (those only make sense for base64).
                        ELSE
                            (SELECT
                                'url' AS encoding,
                                CONVERT(VARCHAR(MAX), k.front_image_url) AS data
                             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
                    END
                ) AS front_image_url,

                -- =========================================================
                -- BACK IMAGE FIELD
                -- Identical logic to front_image_url above, just applied to
                -- the back_end_image_url column and its own bchk detection
                -- result. Kept as a separate CASE block (rather than a
                -- shared helper) because scalar UDFs/inline functions
                -- aren't used here, to keep this as a single self-contained
                -- function per the original design.
                -- =========================================================
                JSON_QUERY(
                    CASE
                        WHEN bchk.IsBase64 = 1 THEN
                            (SELECT
                                'base64' AS encoding,
                                'image'  AS content_type,
                                bchk.StrLen AS encoded_length,
                                CONVERT(VARCHAR(MAX), k.back_end_image_url) AS data
                             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
                        ELSE
                            (SELECT
                                'url' AS encoding,
                                CONVERT(VARCHAR(MAX), k.back_end_image_url) AS data
                             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
                    END
                ) AS back_end_image_url,

                -- selfie_url is passed through unchanged. It is NOT covered
                -- by the base64/URL detection logic in this version, since
                -- only front_image_url and back_end_image_url were reported
                -- as mixed-format columns. If selfie_url turns out to be
                -- mixed too, apply the same fconv/fchk pattern to it.
                k.selfie_url,

                -- Map the numeric status code to a human-readable label.
                -- No ELSE branch: if kyc_status_id holds an unexpected value
                -- outside 0-3, status will come back as JSON null, which
                -- is intentional (surfaces bad data rather than masking it
                -- with a generic default).
                CASE k.kyc_status_id
                    WHEN 0 THEN 'Under Review'
                    WHEN 1 THEN 'Approved'
                    WHEN 2 THEN 'In Progress'
                    WHEN 3 THEN 'Rejected'
                END AS status,

                -- expiry_date uses epoch-zero (CAST(0 AS DATETIME) = 1900-01-01)
                -- as a sentinel for "not set", inherited from how the data
                -- was originally inserted. Convert that sentinel to the
                -- string 'N.A.' rather than exposing the raw 1900-01-01
                -- date, which would be misleading to API consumers.
                CASE
                    WHEN k.expiry_date = CAST(0 AS DATETIME) THEN 'N.A.'
                    ELSE CONVERT(VARCHAR(50), k.expiry_date, 120)  -- style 120 = ODBC canonical 'YYYY-MM-DD HH:MI:SS'
                END AS Expiry_Date,

                -- rejection_reason may be NULL (never rejected) or hold the
                -- literal string 'N.A.' from older inserts. Normalize both
                -- cases to a consistent, descriptive 'Not Rejected' value.
                -- CONVERT(VARCHAR(MAX), ...) here guards against
                -- rejection_reason also being a TEXT/NTEXT column.
                CASE
                    WHEN k.rejection_reason IS NULL
                         OR CONVERT(VARCHAR(MAX), k.rejection_reason) = 'N.A.' THEN 'Not Rejected'
                    ELSE CONVERT(VARCHAR(MAX), k.rejection_reason)
                END AS Rejection_Reason,

                -- submitted_on is passed through unchanged — assumed always
                -- populated (a document can't exist without a submission
                -- timestamp), so no zero-date normalization is applied here.
                k.submitted_on,

                -- Same zero-date sentinel handling as Expiry_Date above.
                -- updated_on stays 0/1900-01-01 until the row is actually
                -- modified after creation.
                CASE
                    WHEN k.updated_on = CAST(0 AS DATETIME) THEN 'N.A.'
                    ELSE CONVERT(VARCHAR(50), k.updated_on, 120)
                END AS Updated_On

            FROM Payo_User_KYC_Documents k WITH (NOLOCK)  -- NOLOCK: dirty-read is acceptable here for a read-only status lookup, avoids blocking on concurrent writes

            -- =============================================================
            -- FRONT IMAGE DETECTION
            -- Two-stage CROSS APPLY:
            --   fconv: converts the TEXT column to VARCHAR(MAX) exactly
            --          once per row, so every subsequent function call
            --          (LEN/PATINDEX/LEFT) reuses this converted value
            --          instead of re-converting repeatedly (cheaper, and
            --          avoids the Msg 8116 "text is invalid" error that
            --          occurs if these functions touch the raw TEXT column).
            --   fchk:  runs the actual base64 heuristic against fconv.StrVal
            --          and exposes both the computed length (StrLen) and
            --          the yes/no verdict (IsBase64) for use above.
            -- =============================================================
            CROSS APPLY (
                SELECT CONVERT(VARCHAR(MAX), k.front_image_url) AS StrVal
            ) AS fconv
            CROSS APPLY (
                SELECT
                    LEN(fconv.StrVal) AS StrLen,

                    -- Base64 heuristic — a string is treated as base64 only if ALL of:
                    --   1. It's not NULL/empty
                    --   2. Its length is a multiple of 4 (base64 output is always padded to a multiple of 4 chars)
                    --   3. It contains ONLY valid base64 alphabet characters: A-Z a-z 0-9 + / =
                    --   4. Any '=' padding characters appear ONLY in the last 2 positions (valid base64 padding is 0, 1, or 2 trailing '=' chars, never in the middle)
                    -- NOTE: This is a heuristic, not a certainty — a URL could
                    -- theoretically satisfy all 4 conditions by coincidence
                    -- (e.g. an unusually formatted path with no invalid chars
                    -- and length%4==0). For a guaranteed-correct classification,
                    -- the schema should store an explicit is_base64/storage_type
                    -- flag column set at write time instead of inferring it here.
                    CASE
                        WHEN fconv.StrVal IS NOT NULL
                             AND LEN(fconv.StrVal) > 0
                             AND LEN(fconv.StrVal) % 4 = 0
                             AND PATINDEX('%[^A-Za-z0-9+/=]%', fconv.StrVal) = 0
                             AND PATINDEX('%=%', LEFT(fconv.StrVal, LEN(fconv.StrVal) - 2)) = 0
                        THEN 1 ELSE 0
                    END AS IsBase64
            ) AS fchk

            -- =============================================================
            -- BACK IMAGE DETECTION
            -- Identical two-stage pattern as above, applied to
            -- back_end_image_url instead of front_image_url.
            -- =============================================================
            CROSS APPLY (
                SELECT CONVERT(VARCHAR(MAX), k.back_end_image_url) AS StrVal
            ) AS bconv
            CROSS APPLY (
                SELECT
                    LEN(bconv.StrVal) AS StrLen,
                    CASE
                        WHEN bconv.StrVal IS NOT NULL
                             AND LEN(bconv.StrVal) > 0
                             AND LEN(bconv.StrVal) % 4 = 0
                             AND PATINDEX('%[^A-Za-z0-9+/=]%', bconv.StrVal) = 0
                             AND PATINDEX('%=%', LEFT(bconv.StrVal, LEN(bconv.StrVal) - 2)) = 0
                        THEN 1 ELSE 0
                    END AS IsBase64
            ) AS bchk

            WHERE k.userid = @userid
            FOR JSON PATH   -- produces the array of record objects
    );

    -- -------------------------------------------------------------------
    -- STEP 3: Wrap the total count and the records array together into
    -- a single JSON object. ISNULL(@Data, '[]') ensures that a user with
    -- zero KYC documents gets back an empty array rather than a JSON null,
    -- so callers can safely iterate the Records field without a null check.
    -- WITHOUT_ARRAY_WRAPPER: prevents SQL Server from wrapping this single
    -- object in an outer [ ] array, since we want one object, not an array
    -- of one object.
    -- -------------------------------------------------------------------
    SELECT @Result = (
            SELECT
                @TotalCount AS Total_Count,
                JSON_QUERY(ISNULL(@Data, '[]')) AS Records
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );

    RETURN @Result;

END;
GO
