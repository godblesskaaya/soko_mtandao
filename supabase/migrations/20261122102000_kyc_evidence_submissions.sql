-- Idempotent KYC submission receipts contain no identity fields or documents.
-- The old submission RPC remains available for installed application versions.
CREATE TABLE public.kyc_submission_receipts (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  request_id uuid NOT NULL,
  payload_digest bytea NOT NULL,
  profile_id uuid NOT NULL REFERENCES public.kyc_profiles(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, request_id)
);
ALTER TABLE public.kyc_submission_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.kyc_submission_receipts FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.kyc_submission_object_exists(p_object_path text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF p_object_path IS NULL OR split_part(p_object_path, '/', 1) <> auth.uid()::text THEN
    RAISE EXCEPTION 'Invalid evidence path';
  END IF;
  RETURN EXISTS (SELECT 1 FROM storage.objects
                 WHERE bucket_id = 'kyc-documents' AND name = p_object_path);
END;
$$;

CREATE OR REPLACE FUNCTION public.get_kyc_submission_receipt(p_request_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  RETURN EXISTS (SELECT 1 FROM public.kyc_submission_receipts
                 WHERE user_id = auth.uid() AND request_id = p_request_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_kyc_profile_idempotent(
  p_request_id uuid, p_payload jsonb
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, extensions, pg_temp AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_digest bytea;
  v_previous public.kyc_submission_receipts%ROWTYPE;
  v_document text := NULLIF(trim(p_payload->>'document_url'), '');
  v_profile_id uuid;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF p_request_id IS NULL OR p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN
    RAISE EXCEPTION 'Invalid KYC submission';
  END IF;
  -- Serialize identical retries before checking the receipt.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_user_id::text || ':' || p_request_id::text, 0));
  v_digest := extensions.digest(convert_to(p_payload::text, 'UTF8'), 'sha256');
  SELECT * INTO v_previous FROM public.kyc_submission_receipts
    WHERE user_id = v_user_id AND request_id = p_request_id;
  IF FOUND THEN
    IF v_previous.payload_digest <> v_digest THEN
      RAISE EXCEPTION 'Submission has already completed with different information; refresh before editing';
    END IF;
    RETURN v_previous.profile_id;
  END IF;

  -- Only an actual object in the caller's own private folder can be attached.
  IF v_document IS NOT NULL THEN
    IF split_part(v_document, '/', 1) <> v_user_id::text OR NOT EXISTS (
      SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'kyc-documents' AND o.name = v_document
    ) THEN RAISE EXCEPTION 'Identity document upload not found'; END IF;
  ELSIF NOT EXISTS (
    SELECT 1 FROM public.kyc_documents d JOIN public.kyc_profiles k ON k.id = d.kyc_profile_id
    WHERE k.user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'Identity document is required';
  END IF;

  v_profile_id := public.submit_kyc_profile(
    p_legal_name => p_payload->>'legal_name',
    p_national_id => p_payload->>'national_id',
    p_date_of_birth => (p_payload->>'date_of_birth')::date,
    p_physical_address => p_payload->>'physical_address',
    p_phone_verified => false,
    p_document_url => v_document,
    p_business_registration_number => p_payload->>'business_registration_number',
    p_tax_identification_number => p_payload->>'tax_identification_number',
    p_business_type => p_payload->>'business_type',
    p_beneficial_owner_name => p_payload->>'beneficial_owner_name',
    p_beneficial_owner_national_id => p_payload->>'beneficial_owner_national_id',
    p_compliance_contact_phone => p_payload->>'compliance_contact_phone',
    p_compliance_contact_email => p_payload->>'compliance_contact_email',
    p_payout_terms_accepted => COALESCE((p_payload->>'payout_terms_accepted')::boolean, false),
    p_payout_terms_version => p_payload->>'payout_terms_version'
  );
  INSERT INTO public.kyc_submission_receipts(user_id, request_id, payload_digest, profile_id)
    VALUES (v_user_id, p_request_id, v_digest, v_profile_id);
  RETURN v_profile_id;
END;
$$;
REVOKE ALL ON FUNCTION public.get_kyc_submission_receipt(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_kyc_profile_idempotent(uuid, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.kyc_submission_object_exists(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_kyc_submission_receipt(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_kyc_profile_idempotent(uuid, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.kyc_submission_object_exists(text) TO authenticated;
