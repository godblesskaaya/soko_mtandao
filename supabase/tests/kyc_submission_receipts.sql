-- Run only on a disposable database; synthetic rows are rolled back.
BEGIN;
SELECT set_config('test.kyc_owner', gen_random_uuid()::text, true),
       set_config('test.kyc_other', gen_random_uuid()::text, true),
       set_config('test.kyc_req', gen_random_uuid()::text, true);
INSERT INTO auth.users(id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, is_super_admin, created_at, updated_at, is_sso_user, is_anonymous)
SELECT id, 'authenticated', 'authenticated', id::text || '@kyc-test.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, false, now(), now(), false, false
FROM (VALUES (current_setting('test.kyc_owner')::uuid), (current_setting('test.kyc_other')::uuid)) users(id);
INSERT INTO storage.objects(bucket_id,name) VALUES ('kyc-documents', current_setting('test.kyc_owner') || '/identity.jpg');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('test.kyc_owner'), true);
DO $$ DECLARE p jsonb; result1 uuid; result2 uuid; BEGIN
  p := jsonb_build_object('legal_name','Synthetic','national_id','TEST', 'date_of_birth','1990-01-01', 'physical_address','Test', 'document_url', current_setting('test.kyc_owner') || '/identity.jpg', 'business_type','test', 'beneficial_owner_name','Test', 'beneficial_owner_national_id','TEST', 'compliance_contact_phone','+255700000000', 'compliance_contact_email','test@example.invalid', 'payout_terms_accepted',true, 'payout_terms_version','test');
  result1 := public.submit_kyc_profile_idempotent(current_setting('test.kyc_req')::uuid,p);
  result2 := public.submit_kyc_profile_idempotent(current_setting('test.kyc_req')::uuid,p);
  IF result1 IS DISTINCT FROM result2 OR NOT public.get_kyc_submission_receipt(current_setting('test.kyc_req')::uuid) THEN RAISE EXCEPTION 'receipt not idempotent'; END IF;
  BEGIN
    PERFORM public.submit_kyc_profile_idempotent(current_setting('test.kyc_req')::uuid, p || '{"legal_name":"Changed"}'::jsonb);
    RAISE EXCEPTION 'changed replay accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%different information%' THEN RAISE; END IF; END;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.kyc_other'), true);
DO $$ BEGIN
  IF has_function_privilege('authenticated', 'public.submit_kyc_profile_legacy_unchecked(text,text,date,text,boolean,text,text,text,text,text,text,text,text,boolean,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'legacy unchecked submission is exposed';
  END IF;
  IF public.get_kyc_submission_receipt(current_setting('test.kyc_req')::uuid) THEN RAISE EXCEPTION 'cross-account receipt leaked'; END IF;
  BEGIN
    PERFORM public.submit_kyc_profile('Test','ID','1990-01-01'::date,'Address',false,current_setting('test.kyc_owner') || '/identity.jpg');
    RAISE EXCEPTION 'legacy cross-account document accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Identity document upload not found%' THEN RAISE; END IF; END;
  BEGIN
    PERFORM public.kyc_submission_object_exists(current_setting('test.kyc_owner') || '/identity.jpg');
    RAISE EXCEPTION 'cross-account object accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Invalid evidence path%' THEN RAISE; END IF; END;
END $$;
ROLLBACK;
