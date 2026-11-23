-- Run against a migrated local/staging database only. All fixtures roll back.
BEGIN;
SELECT set_config('test.personal_user', gen_random_uuid()::text, true),
       set_config('test.personal_other', gen_random_uuid()::text, true),
       set_config('test.personal_request', gen_random_uuid()::text, true);
INSERT INTO auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
                       raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
SELECT id, 'authenticated', 'authenticated', id::text || '@personal-kyc-test.invalid',
       '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()
FROM (VALUES (current_setting('test.personal_user')::uuid),
             (current_setting('test.personal_other')::uuid)) AS users(id);
INSERT INTO storage.objects(bucket_id, name) VALUES
  ('kyc-documents', current_setting('test.personal_user') || '/test.jpg'),
  ('kyc-documents', current_setting('test.personal_other') || '/test.jpg');

SELECT set_config('request.jwt.claim.sub', current_setting('test.personal_user'), true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  v_payload jsonb := jsonb_build_object(
    'legal_name', 'Test Person', 'national_id', 'test-id',
    'date_of_birth', '1990-01-01', 'physical_address', 'Test address',
    'personal_contact_phone', '+255700000000',
    'document_url', current_setting('test.personal_user') || '/test.jpg');
  v_first uuid;
  v_again uuid;
  v_denied boolean := false;
BEGIN
  v_first := public.submit_personal_kyc_idempotent(current_setting('test.personal_request')::uuid, v_payload);
  v_again := public.submit_personal_kyc_idempotent(current_setting('test.personal_request')::uuid, v_payload);
  IF v_first <> v_again OR NOT public.get_kyc_submission_receipt(current_setting('test.personal_request')::uuid) THEN
    RAISE EXCEPTION 'Submission retry did not return the original receipt';
  END IF;
  BEGIN
    PERFORM public.submit_personal_kyc_idempotent(current_setting('test.personal_request')::uuid,
      v_payload || '{"legal_name":"Changed"}'::jsonb);
  EXCEPTION WHEN OTHERS THEN v_denied := true; END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Changed replay was accepted'; END IF;
  v_denied := false;
  BEGIN
    PERFORM public.submit_personal_kyc_idempotent(gen_random_uuid(),
      v_payload || jsonb_build_object('document_url', current_setting('test.personal_other') || '/test.jpg'));
  EXCEPTION WHEN OTHERS THEN v_denied := true; END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Other account evidence was accepted'; END IF;
END;
$$;
RESET ROLE;
DO $$ BEGIN
  IF (SELECT count(*) FROM public.kyc_documents d JOIN public.kyc_profiles k ON k.id = d.kyc_profile_id
      WHERE k.user_id = current_setting('test.personal_user')::uuid) <> 1 THEN
    RAISE EXCEPTION 'Retry created duplicate documents';
  END IF;
  IF (SELECT phone_verified FROM public.kyc_profiles WHERE user_id = current_setting('test.personal_user')::uuid) THEN
    RAISE EXCEPTION 'Self-submission marked phone as verified';
  END IF;
END; $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.personal_other'), true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  IF public.get_kyc_submission_receipt(current_setting('test.personal_request')::uuid) THEN
    RAISE EXCEPTION 'Receipt leaked across accounts';
  END IF;
END; $$;
ROLLBACK;
