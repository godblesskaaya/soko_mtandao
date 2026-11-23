-- Preserve the installed-client RPC signature while preventing it from
-- attaching another user's private evidence or a non-existent object.
BEGIN;
ALTER FUNCTION public.submit_kyc_profile(text,text,date,text,boolean,text,text,text,text,text,text,text,text,boolean,text)
  RENAME TO submit_kyc_profile_legacy_unchecked;
REVOKE ALL ON FUNCTION public.submit_kyc_profile_legacy_unchecked(text,text,date,text,boolean,text,text,text,text,text,text,text,text,boolean,text)
  FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.submit_kyc_profile(
  p_legal_name text, p_national_id text, p_date_of_birth date, p_physical_address text,
  p_phone_verified boolean DEFAULT false, p_document_url text DEFAULT NULL,
  p_business_registration_number text DEFAULT NULL, p_tax_identification_number text DEFAULT NULL,
  p_business_type text DEFAULT NULL, p_beneficial_owner_name text DEFAULT NULL,
  p_beneficial_owner_national_id text DEFAULT NULL, p_compliance_contact_phone text DEFAULT NULL,
  p_compliance_contact_email text DEFAULT NULL, p_payout_terms_accepted boolean DEFAULT false,
  p_payout_terms_version text DEFAULT 'azampay-payouts-v1'
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF NULLIF(trim(p_document_url), '') IS NOT NULL THEN
    IF split_part(p_document_url, '/', 1) <> v_user::text OR NOT EXISTS (
      SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'kyc-documents' AND o.name = p_document_url
    ) THEN RAISE EXCEPTION 'Identity document upload not found'; END IF;
  END IF;
  RETURN public.submit_kyc_profile_legacy_unchecked(
    p_legal_name, p_national_id, p_date_of_birth, p_physical_address, p_phone_verified,
    p_document_url, p_business_registration_number, p_tax_identification_number,
    p_business_type, p_beneficial_owner_name, p_beneficial_owner_national_id,
    p_compliance_contact_phone, p_compliance_contact_email, p_payout_terms_accepted,
    p_payout_terms_version
  );
END; $$;
REVOKE ALL ON FUNCTION public.submit_kyc_profile(text,text,date,text,boolean,text,text,text,text,text,text,text,text,boolean,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_kyc_profile(text,text,date,text,boolean,text,text,text,text,text,text,text,text,boolean,text) TO authenticated, service_role;
COMMIT;
