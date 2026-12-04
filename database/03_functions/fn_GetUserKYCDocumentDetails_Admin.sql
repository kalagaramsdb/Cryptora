/****** Object:  UserDefinedFunction [dbo].[fn_GetUserKYCDocumentDetails_Admin]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================================================
-- Function:    fn_GetUserKYCDocumentDetails_Admin
--
-- Purpose:     Single, reusable definition of "what a KYC document row looks
--              like" for one user. This is the projection that used to be
--              duplicated verbatim inside both branches of
--              fn_GetUserKYCDocumentsJSON_Admin.
--
--              Normalization note (BCNF-style de-duplication):
--              The per-document CASE/formatting logic (status label,
--              expiry-date normalization, rejection-reason default,
--              country lookup, etc.) is a set of attributes that all
--              functionally depend on KYC_doc_id alone -- not on which
--              branch of the caller happened to compute them. Having two
--              copies of that logic meant a determinant (KYC_doc_id) had
--              two independently-maintainable sets of dependent
--              attributes, which is exactly the kind of redundancy BCNF
--              exists to remove. Pulling it into one inline table-valued
--              function makes KYC_doc_id -> {document_type, Country,
--              status, ...} defined in exactly one place; both branches
--              of the JSON function now just APPLY into it.
--
-- Parameters:  @userid INT - user to fetch KYC documents for.
--
-- Returns:     TABLE - one row per KYC document belonging to @userid.
-- =============================================================================
CREATE FUNCTION [dbo].[fn_GetUserKYCDocumentDetails_Admin]
(
    @userid INT
)
RETURNS TABLE
AS
RETURN
(
    SELECT
        k.KYC_doc_id,
        k.document_type,

        -- Normalize missing document numbers to '0'
        CASE
            WHEN k.document_number = 'N.A.' THEN '0'
            ELSE k.document_number
        END AS Document_Number,

        k.issuing_country,

        -- Resolve issuing country name from country code
        CASE
            WHEN k.issuing_country <> 'N.A.' THEN
                (SELECT c.country_name
                 FROM Payo_Country_List c
                 WHERE c.country_short_code = k.issuing_country)
        END AS Country,

        k.front_image_url,
        k.back_end_image_url,
        k.selfie_url,

        -- Map numeric KYC status to a readable label
        CASE k.kyc_status_id
            WHEN 0 THEN 'Under Review'
            WHEN 1 THEN 'Approved'
            WHEN 2 THEN 'In Progress'
            WHEN 3 THEN 'Rejected'
        END AS status,

        -- Treat zero-date as "not set"
        CASE
            WHEN k.expiry_date = CAST(0 AS DATETIME) THEN 'N.A.'
            ELSE CONVERT(VARCHAR(50), k.expiry_date, 120)
        END AS Expiry_Date,

        -- Default rejection reason when none is recorded
        CASE
            WHEN k.rejection_reason IS NULL
                 OR CONVERT(VARCHAR(MAX), k.rejection_reason) = 'N.A.' THEN 'Not Rejected'
            ELSE CONVERT(VARCHAR(MAX), k.rejection_reason)
        END AS Rejection_Reason,

        k.submitted_on,

        -- Treat zero-date as "not set"
        CASE
            WHEN k.updated_on = CAST(0 AS DATETIME) THEN 'N.A.'
            ELSE CONVERT(VARCHAR(50), k.updated_on, 120)
        END AS Updated_On

    FROM Payo_User_KYC_Documents k WITH (NOLOCK)
    WHERE k.userid = @userid
);
GO
