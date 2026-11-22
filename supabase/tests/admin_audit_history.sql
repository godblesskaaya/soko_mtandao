-- Run after migrations as database owner on a disposable Supabase database:
-- psql -v ON_ERROR_STOP=1 -f supabase/tests/admin_audit_history.sql
-- All fixtures and changes are rolled back.
BEGIN;
SELECT set_config('test.audit_admin', gen_random_uuid()::text, true),
       set_config('test.audit_nonadmin', gen_random_uuid()::text, true),
       set_config('test.audit_marker', gen_random_uuid()::text, true);

INSERT INTO auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, is_super_admin, created_at, updated_at,
  is_sso_user, is_anonymous)
SELECT id, 'authenticated', 'authenticated', id::text || '@audit-test.invalid',
  '', now(), '{"provider":"email","providers":["email"]}'::jsonb,
  '{}'::jsonb, false, now(), now(), false, false
FROM (VALUES (current_setting('test.audit_admin')::uuid),
             (current_setting('test.audit_nonadmin')::uuid)) AS identities(id);
INSERT INTO public.user_roles(user_id, role_id)
SELECT current_setting('test.audit_admin')::uuid, id
FROM public.roles WHERE name = 'system_admin';

INSERT INTO public.audit_log(actor_user_id, event_type, entity_type, entity_id, payload, created_at)
SELECT current_setting('test.audit_admin')::uuid, 'audit_fixture', 'fixture',
  current_setting('test.audit_marker'),
  jsonb_build_object('reason', 'recorded reason ' || n, 'secret', 'must-not-be-returned'),
  now() - n * interval '1 second'
FROM generate_series(1, 3) AS n;

DO $$
BEGIN
  IF has_function_privilege('anon', 'public.admin_audit_history(text,integer,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous users can execute audit history';
  END IF;
  IF NOT public.is_system_admin(current_setting('test.audit_admin')::uuid) THEN
    RAISE EXCEPTION 'Test setup could not grant admin role';
  END IF;
END;
$$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('test.audit_nonadmin'), true);
DO $$
BEGIN
  BEGIN
    PERFORM * FROM public.admin_audit_history(current_setting('test.audit_marker'), 0, 2);
    RAISE EXCEPTION 'Non-admin could read audit history';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM = 'Non-admin could read audit history' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%Only system admins%' THEN RAISE; END IF;
  END;
END;
$$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.audit_admin'), true);
DO $$
DECLARE
  v_first jsonb;
  v_second jsonb;
  v_last jsonb;
BEGIN
  SELECT to_jsonb(a) INTO v_first FROM public.admin_audit_history(current_setting('test.audit_marker'), 0, 1) a;
  SELECT to_jsonb(a) INTO v_second FROM public.admin_audit_history(current_setting('test.audit_marker'), 1, 1) a;
  SELECT to_jsonb(a) INTO v_last FROM public.admin_audit_history(current_setting('test.audit_marker'), 2, 1) a;
  IF v_first->>'reason' <> 'recorded reason 1' OR v_second->>'reason' <> 'recorded reason 2'
      OR v_last->>'reason' <> 'recorded reason 3' THEN
    RAISE EXCEPTION 'Audit search, reason extraction or paging is incorrect';
  END IF;
  IF v_first ? 'payload' OR v_first::text LIKE '%must-not-be-returned%' THEN
    RAISE EXCEPTION 'Private payload data leaked from audit history';
  END IF;
  IF v_first->>'actor_user_id' <> current_setting('test.audit_admin')
      OR v_first->>'entity_id' <> current_setting('test.audit_marker') THEN
    RAISE EXCEPTION 'Audit actor or target missing';
  END IF;
  BEGIN
    PERFORM * FROM public.admin_audit_history('', 0, 101);
    RAISE EXCEPTION 'Unbounded page accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM = 'Unbounded page accepted' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%Invalid pagination%' THEN RAISE; END IF;
  END;
END;
$$;
ROLLBACK;
