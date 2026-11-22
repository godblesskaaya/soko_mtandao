-- Run as a database owner after migrations on a disposable Supabase database:
-- psql -v ON_ERROR_STOP=1 -f supabase/tests/admin_case_activity.sql
-- The transaction is rolled back; UUIDs and identities are unique to this run.
BEGIN;
SELECT set_config('test.case_admin', gen_random_uuid()::text, true),
       set_config('test.case_nonadmin', gen_random_uuid()::text, true),
       set_config('test.case_booking', gen_random_uuid()::text, true),
       set_config('test.case_dispute', gen_random_uuid()::text, true),
       set_config('test.case_refund', gen_random_uuid()::text, true);

INSERT INTO auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, is_super_admin, created_at, updated_at,
  is_sso_user, is_anonymous)
SELECT id, 'authenticated', 'authenticated', id::text || '@case-test.invalid',
  '', now(), '{"provider":"email","providers":["email"]}'::jsonb,
  '{}'::jsonb, false, now(), now(), false, false
FROM (VALUES (current_setting('test.case_admin')::uuid),
             (current_setting('test.case_nonadmin')::uuid)) AS identities(id);

INSERT INTO public.user_roles(user_id, role_id)
SELECT current_setting('test.case_admin')::uuid, id
FROM public.roles WHERE name = 'system_admin';
DO $$ BEGIN
  IF NOT public.is_system_admin(current_setting('test.case_admin')::uuid) THEN
    RAISE EXCEPTION 'Test setup could not grant system_admin';
  END IF;
  IF public.is_system_admin(current_setting('test.case_nonadmin')::uuid) THEN
    RAISE EXCEPTION 'Test non-admin unexpectedly has system_admin';
  END IF;
END $$;

INSERT INTO public.bookings(id, ticket_number)
VALUES (current_setting('test.case_booking')::uuid, 'CASE-' || current_setting('test.case_booking'));
INSERT INTO public.disputes(id, booking_id, ticket_number, submitted_by, status, category, description)
VALUES (current_setting('test.case_dispute')::uuid, current_setting('test.case_booking')::uuid,
  'CASE-' || current_setting('test.case_dispute'), current_setting('test.case_nonadmin')::uuid,
  'submitted', 'general', 'Case activity regression');
INSERT INTO public.refunds(id, booking_id, amount, currency, status)
VALUES (current_setting('test.case_refund')::uuid, current_setting('test.case_booking')::uuid,
  10, 'TZS', 'pending');
UPDATE public.refunds SET status = 'failed' WHERE id = current_setting('test.case_refund')::uuid;

-- Access must require the authenticated role plus a real administrator identity.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('test.case_nonadmin'), true);
DO $$
DECLARE denied boolean := false;
BEGIN
  IF EXISTS (SELECT 1 FROM public.admin_case_activity
      WHERE case_id IN (current_setting('test.case_dispute')::uuid, current_setting('test.case_refund')::uuid)) THEN
    RAISE EXCEPTION 'Non-admin can read case activity';
  END IF;
  BEGIN
    PERFORM public.add_admin_case_note('refund', current_setting('test.case_refund')::uuid, 'unauthorized');
  EXCEPTION WHEN raise_exception THEN denied := true;
  END;
  IF NOT denied THEN RAISE EXCEPTION 'Non-admin can add case activity'; END IF;
  IF has_table_privilege('authenticated', 'public.admin_case_activity', 'INSERT')
      OR has_table_privilege('authenticated', 'public.admin_case_activity', 'UPDATE')
      OR has_table_privilege('authenticated', 'public.admin_case_activity', 'DELETE') THEN
    RAISE EXCEPTION 'Authenticated clients can mutate activity directly';
  END IF;
  IF has_table_privilege('authenticated', 'public.disputes', 'UPDATE')
      OR has_function_privilege('authenticated', 'public.set_dispute_status(uuid,text,text)', 'EXECUTE')
      OR has_function_privilege('anon', 'public.admin_review_dispute(uuid,text,text,timestamptz)', 'EXECUTE') THEN
    RAISE EXCEPTION 'A client can bypass dispute review protections';
  END IF;
  denied := false;
  BEGIN
    PERFORM public.admin_review_dispute(current_setting('test.case_dispute')::uuid,
      'resolved', 'unauthorized', now());
  EXCEPTION WHEN raise_exception THEN denied := true;
  END;
  IF NOT denied THEN RAISE EXCEPTION 'Non-admin can review disputes'; END IF;
END $$;

SELECT set_config('request.jwt.claim.sub', current_setting('test.case_admin'), true);
DO $$
DECLARE denied boolean := false; v_updated_at timestamptz;
BEGIN
  IF (SELECT count(*) FROM public.admin_case_activity
      WHERE case_id = current_setting('test.case_refund')::uuid) <> 2 THEN
    RAISE EXCEPTION 'Refund creation and status transition were not recorded';
  END IF;
  SELECT updated_at INTO v_updated_at FROM public.disputes
    WHERE id = current_setting('test.case_dispute')::uuid;
  BEGIN
    PERFORM public.admin_review_dispute(current_setting('test.case_dispute')::uuid,
      'resolved', '', v_updated_at);
  EXCEPTION WHEN raise_exception THEN denied := true;
  END;
  IF NOT denied THEN RAISE EXCEPTION 'Empty dispute decision reason accepted'; END IF;
  denied := false;
  BEGIN
    PERFORM public.admin_review_dispute(current_setting('test.case_dispute')::uuid,
      'resolved', 'Stale decision', v_updated_at - interval '1 second');
  EXCEPTION WHEN raise_exception THEN denied := true;
  END;
  IF NOT denied OR (SELECT status FROM public.disputes
      WHERE id = current_setting('test.case_dispute')::uuid) <> 'submitted' THEN
    RAISE EXCEPTION 'Stale dispute decision was accepted';
  END IF;
  PERFORM public.admin_review_dispute(current_setting('test.case_dispute')::uuid,
    'resolved', 'Investigation complete', v_updated_at);
  PERFORM public.add_admin_case_note('refund', current_setting('test.case_refund')::uuid, 'Contacted provider');
  IF NOT EXISTS (SELECT 1 FROM public.admin_case_activity
      WHERE case_id = current_setting('test.case_dispute')::uuid AND event_type = 'status_changed'
        AND previous_status = 'submitted' AND new_status = 'resolved'
        AND actor_user_id = current_setting('test.case_admin')::uuid AND note = 'Investigation complete') THEN
    RAISE EXCEPTION 'Dispute decision was not recorded with its actor and reason';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_case_activity
      WHERE case_id = current_setting('test.case_refund')::uuid AND event_type = 'note'
        AND actor_user_id = current_setting('test.case_admin')::uuid AND note = 'Contacted provider') THEN
    RAISE EXCEPTION 'Refund work note was not recorded';
  END IF;
END $$;

-- The append-only guard applies even to a table owner.
RESET ROLE;
DO $$
DECLARE denied boolean := false;
BEGIN
  BEGIN
    DELETE FROM public.admin_case_activity WHERE case_id = current_setting('test.case_refund')::uuid;
  EXCEPTION WHEN raise_exception THEN denied := true;
  END;
  IF NOT denied THEN RAISE EXCEPTION 'Case activity could be deleted'; END IF;
END $$;
ROLLBACK;
