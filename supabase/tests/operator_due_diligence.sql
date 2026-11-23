-- Execute as database owner against a disposable, migrated Supabase database.
-- Uses synthetic accounts and rolls back all changes.
BEGIN;
SELECT set_config('test.dd_owner', gen_random_uuid()::text, true),
       set_config('test.dd_other', gen_random_uuid()::text, true),
       set_config('test.dd_admin', gen_random_uuid()::text, true),
       set_config('test.dd_application', gen_random_uuid()::text, true);
INSERT INTO auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, is_super_admin, created_at, updated_at,
  is_sso_user, is_anonymous)
SELECT id, 'authenticated', 'authenticated', id::text || '@dd-test.invalid', '', now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, false, now(), now(), false, false
FROM (VALUES (current_setting('test.dd_owner')::uuid),
             (current_setting('test.dd_other')::uuid),
             (current_setting('test.dd_admin')::uuid)) AS identities(id);
INSERT INTO public.user_roles(user_id, role_id)
SELECT current_setting('test.dd_admin')::uuid, id FROM public.roles WHERE name = 'system_admin';
INSERT INTO public.operator_applications(id, user_id) VALUES
(current_setting('test.dd_application')::uuid, current_setting('test.dd_owner')::uuid);
DO $$ BEGIN
  IF has_table_privilege('authenticated','public.operator_due_diligence','SELECT')
      OR has_table_privilege('authenticated','public.operator_due_diligence','UPDATE')
      OR has_table_privilege('authenticated','public.operator_due_diligence_reviews','SELECT')
      OR has_function_privilege('anon','public.get_operator_due_diligence(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'Unexpected direct privileges';
  END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('test.dd_owner'), true);
DO $$ DECLARE a uuid := current_setting('test.dd_application')::uuid; r jsonb; BEGIN
  IF public.get_operator_due_diligence(a) IS NOT NULL THEN RAISE EXCEPTION 'Unexpected declaration'; END IF;
  r := public.save_operator_due_diligence(a, NULL, NULL, '[]'::jsonb, 0);
  IF r->>'status' <> 'requires_review' OR (r->>'version')::int <> 1 THEN RAISE EXCEPTION 'Draft failed'; END IF;
  BEGIN
    PERFORM public.save_operator_due_diligence(a, 'owner', 'authority', '[]'::jsonb, 0);
    RAISE EXCEPTION 'stale accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%changed%' THEN RAISE; END IF; END;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.dd_other'), true);
DO $$ DECLARE a uuid := current_setting('test.dd_application')::uuid; BEGIN
  BEGIN
    PERFORM public.get_operator_due_diligence(a);
    RAISE EXCEPTION 'cross-user read accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Not permitted%' THEN RAISE; END IF; END;
  BEGIN
    PERFORM public.save_operator_due_diligence(a, 'owner', 'authority', '[]'::jsonb, 1);
    RAISE EXCEPTION 'cross-user write accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Only the applicant%' THEN RAISE; END IF; END;
  BEGIN
    PERFORM public.review_operator_due_diligence(a, 'approved', 'registry', 'ref', 'checked', NULL, 1);
    RAISE EXCEPTION 'non-admin approved';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Only system admins%' THEN RAISE; END IF; END;
  BEGIN
    PERFORM * FROM public.get_operator_due_diligence_history(a, 0, 20);
    RAISE EXCEPTION 'non-admin read history';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Only system admins%' THEN RAISE; END IF; END;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.dd_admin'), true);
DO $$ DECLARE a uuid := current_setting('test.dd_application')::uuid; BEGIN
  BEGIN
    PERFORM public.review_operator_due_diligence(a, 'approved', 'registry', 'ref', 'checked', NULL, 1);
    RAISE EXCEPTION 'incomplete approved';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Complete the property authority%' THEN RAISE; END IF; END;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.dd_owner'), true);
DO $$ DECLARE a uuid := current_setting('test.dd_application')::uuid; r jsonb; BEGIN
  r := public.save_operator_due_diligence(a, 'authorized_manager', 'Appointment evidence provided',
    '[{"name":"Owner A","entity_type":"person","control_description":"controlling owner"},{"name":"Owner B","entity_type":"company","control_description":"co-owner"}]'::jsonb, 1);
  IF jsonb_array_length(r->'beneficial_owners') <> 2 OR (r->>'version')::int <> 2 THEN RAISE EXCEPTION 'Multiple owners not saved'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.dd_admin'), true);
DO $$ DECLARE a uuid := current_setting('test.dd_application')::uuid; r jsonb; BEGIN
  BEGIN
    PERFORM public.review_operator_due_diligence(a, 'approved', NULL, NULL, NULL, NULL, 2);
    RAISE EXCEPTION 'unverified approved';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%requires an independent verification%' THEN RAISE; END IF; END;
  BEGIN
    PERFORM public.review_operator_due_diligence(a, 'approved', 'registry', 'ref', 'checked', NULL, 1);
    RAISE EXCEPTION 'stale review accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%changed%' THEN RAISE; END IF; END;
  r := public.review_operator_due_diligence(a, 'approved', 'independent registry check', 'private reference', 'internal only', NULL, 2);
  IF r->>'status' <> 'approved' OR r->>'internal_notes' <> 'internal only' OR (r->>'version')::int <> 3 THEN RAISE EXCEPTION 'Review failed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.get_operator_due_diligence_history(a, 0, 20) h
      WHERE h.declaration_version = 2 AND h.decision = 'approved' AND h.internal_notes = 'internal only') THEN
    RAISE EXCEPTION 'Review history missing';
  END IF;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.dd_owner'), true);
DO $$ DECLARE a uuid := current_setting('test.dd_application')::uuid; r jsonb; BEGIN
  r := public.get_operator_due_diligence(a);
  IF r->>'internal_notes' IS NOT NULL OR r->>'review_evidence_reference' IS NOT NULL OR r->>'review_method' IS NOT NULL THEN
    RAISE EXCEPTION 'Internal review data leaked';
  END IF;
  r := public.save_operator_due_diligence(a, 'authorized_manager', 'Appointment evidence provided',
    '[{"name":"Owner A","entity_type":"person","control_description":"controlling owner"},{"name":"Owner B","entity_type":"company","control_description":"co-owner"}]'::jsonb, 3);
  IF r->>'status' <> 'approved' OR (r->>'version')::int <> 3 THEN RAISE EXCEPTION 'Unchanged save invalidated review'; END IF;
  r := public.save_operator_due_diligence(a, 'owner', 'Updated authority', '[]'::jsonb, 3);
  IF r->>'status' <> 'requires_review' OR (r->>'version')::int <> 4 THEN RAISE EXCEPTION 'Changed data did not invalidate review'; END IF;
END $$;
ROLLBACK;
