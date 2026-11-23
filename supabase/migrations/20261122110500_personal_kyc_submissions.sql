-- Personal identity can be reviewed independently of property and business KYC.
-- This does not verify a phone or enable a hotel, listing or payout.
ALTER TABLE public.kyc_profiles ADD COLUMN IF NOT EXISTS personal_contact_phone text;

CREATE OR REPLACE FUNCTION public.submit_personal_kyc_idempotent(
  p_request_id uuid, p_payload jsonb
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, extensions, pg_temp AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_digest bytea;
  v_previous public.kyc_submission_receipts%ROWTYPE;
  v_document text := NULLIF(trim(p_payload->>'document_url'), '');
  v_phone text := NULLIF(trim(p_payload->>'personal_contact_phone'), '');
  v_profile_id uuid;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF p_request_id IS NULL OR p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN
    RAISE EXCEPTION 'Invalid personal KYC submission';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_user_id::text || ':' || p_request_id::text, 0));
  v_digest := extensions.digest(convert_to('personal_kyc:' || p_payload::text, 'UTF8'), 'sha256');
  SELECT * INTO v_previous FROM public.kyc_submission_receipts
    WHERE user_id = v_user_id AND request_id = p_request_id;
  IF FOUND THEN
    IF v_previous.payload_digest <> v_digest THEN
      RAISE EXCEPTION 'Submission has already completed with different information; refresh before editing';
    END IF;
    RETURN v_previous.profile_id;
  END IF;

  IF NULLIF(trim(p_payload->>'legal_name'), '') IS NULL
     OR NULLIF(trim(p_payload->>'national_id'), '') IS NULL
     OR NULLIF(trim(p_payload->>'date_of_birth'), '') IS NULL
     OR NULLIF(trim(p_payload->>'physical_address'), '') IS NULL THEN
    RAISE EXCEPTION 'Personal identity details are incomplete';
  END IF;
  IF v_phone IS NOT NULL AND v_phone !~ '^\+[1-9][0-9]{7,14}$' THEN
    RAISE EXCEPTION 'Use an international phone number beginning with +';
  END IF;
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

  INSERT INTO public.kyc_profiles (
    user_id, legal_name, national_id, date_of_birth, physical_address,
    personal_contact_phone, phone_verified, status, submitted_at, updated_at
  ) VALUES (
    v_user_id, trim(p_payload->>'legal_name'), trim(p_payload->>'national_id'),
    (p_payload->>'date_of_birth')::date, trim(p_payload->>'physical_address'),
    v_phone, false, 'submitted', now(), now()
  ) ON CONFLICT (user_id) DO UPDATE SET
    legal_name = EXCLUDED.legal_name,
    national_id = EXCLUDED.national_id,
    date_of_birth = EXCLUDED.date_of_birth,
    physical_address = EXCLUDED.physical_address,
    personal_contact_phone = EXCLUDED.personal_contact_phone,
    phone_verified = CASE
      WHEN EXCLUDED.personal_contact_phone IS NOT NULL
       AND public.kyc_profiles.personal_contact_phone IS NOT DISTINCT FROM EXCLUDED.personal_contact_phone
      THEN public.kyc_profiles.phone_verified ELSE false END,
    status = 'submitted', submitted_at = now(), reviewed_by = NULL,
    review_notes = NULL, updated_at = now()
  RETURNING id INTO v_profile_id;

  IF v_document IS NOT NULL THEN
    INSERT INTO public.kyc_documents(kyc_profile_id, document_type, document_url, is_encrypted)
    VALUES (v_profile_id, 'identity', v_document, true);
  END IF;
  INSERT INTO public.kyc_submission_receipts(user_id, request_id, payload_digest, profile_id)
  VALUES (v_user_id, p_request_id, v_digest, v_profile_id);
  PERFORM public.log_audit_event(
    p_event_type => 'personal_kyc_submitted', p_entity_type => 'kyc_profile',
    p_entity_id => v_profile_id::text, p_payload => '{}'::jsonb, p_actor_user_id => v_user_id
  );
  RETURN v_profile_id;
END;
$$;
REVOKE ALL ON FUNCTION public.submit_personal_kyc_idempotent(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_personal_kyc_idempotent(uuid, jsonb) TO authenticated;
