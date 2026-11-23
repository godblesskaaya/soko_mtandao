-- Run as owner on a disposable migrated database. All synthetic data rolls back.
BEGIN;
SELECT set_config('test.evidence_owner', gen_random_uuid()::text, true),
       set_config('test.evidence_other', gen_random_uuid()::text, true),
       set_config('test.evidence_app', gen_random_uuid()::text, true),
       set_config('test.evidence_id', gen_random_uuid()::text, true);
INSERT INTO auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, is_super_admin, created_at, updated_at, is_sso_user, is_anonymous)
SELECT id, 'authenticated', 'authenticated', id::text || '@evidence-test.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, false, now(), now(), false, false
FROM (VALUES (current_setting('test.evidence_owner')::uuid), (current_setting('test.evidence_other')::uuid)) AS users(id);
INSERT INTO public.operator_applications(id,user_id) VALUES(current_setting('test.evidence_app')::uuid, current_setting('test.evidence_owner')::uuid);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('test.evidence_owner'), true);
SELECT public.save_operator_due_diligence(current_setting('test.evidence_app')::uuid, 'owner', 'Property owner', '[]'::jsonb, 0);
SELECT public.begin_operator_authority_evidence(current_setting('test.evidence_app')::uuid,current_setting('test.evidence_id')::uuid,'property_authority','jpg');
DO $$ BEGIN
  BEGIN
    PERFORM public.attach_operator_authority_evidence(current_setting('test.evidence_id')::uuid,1);
    RAISE EXCEPTION 'missing object accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%upload not found%' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
INSERT INTO storage.objects(bucket_id,name) VALUES ('kyc-documents', current_setting('test.evidence_owner') || '/authority/' || current_setting('test.evidence_id') || '.jpg');
SET LOCAL ROLE authenticated;
SELECT public.attach_operator_authority_evidence(current_setting('test.evidence_id')::uuid,1);
DO $$ BEGIN
  IF (SELECT count(*) FROM public.get_operator_authority_evidence(current_setting('test.evidence_app')::uuid)) <> 1 THEN RAISE EXCEPTION 'attached evidence missing'; END IF;
  IF (public.attach_operator_authority_evidence(current_setting('test.evidence_id')::uuid,1)->>'version')::integer <> 2 THEN RAISE EXCEPTION 'retry changed version'; END IF;
  IF NOT public.operator_evidence_is_attached(current_setting('test.evidence_owner') || '/authority/' || current_setting('test.evidence_id') || '.jpg') THEN RAISE EXCEPTION 'evidence not protected'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.evidence_other'), true);
DO $$ BEGIN
  BEGIN
    PERFORM * FROM public.get_operator_authority_evidence(current_setting('test.evidence_app')::uuid);
    RAISE EXCEPTION 'cross-user access accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Not permitted%' THEN RAISE; END IF; END;
  BEGIN
    PERFORM public.attach_operator_authority_evidence(current_setting('test.evidence_id')::uuid,2);
    RAISE EXCEPTION 'cross-user attach accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Evidence not found%' THEN RAISE; END IF; END;
END $$;
ROLLBACK;
