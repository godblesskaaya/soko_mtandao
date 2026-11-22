-- Run on a migrated disposable Supabase database with psql -v ON_ERROR_STOP=1.
BEGIN;
SELECT set_config('test.notify_admin1', gen_random_uuid()::text, true),
       set_config('test.notify_admin2', gen_random_uuid()::text, true),
       set_config('test.notify_user', gen_random_uuid()::text, true),
       set_config('test.notify_booking', gen_random_uuid()::text, true),
       set_config('test.notify_refund', gen_random_uuid()::text, true);
INSERT INTO auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, is_super_admin, created_at, updated_at,
  is_sso_user, is_anonymous)
SELECT id, 'authenticated', 'authenticated', id::text || '@notification-test.invalid', '', now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
  false, now(), now(), false, false
FROM (VALUES (current_setting('test.notify_admin1')::uuid),
             (current_setting('test.notify_admin2')::uuid),
             (current_setting('test.notify_user')::uuid)) AS users(id);
INSERT INTO public.user_roles(user_id, role_id)
SELECT admins.id, roles.id FROM public.roles CROSS JOIN (VALUES
  (current_setting('test.notify_admin1')::uuid),
  (current_setting('test.notify_admin2')::uuid)) AS admins(id)
WHERE roles.name = 'system_admin';
INSERT INTO public.bookings(id, ticket_number)
VALUES (current_setting('test.notify_booking')::uuid, 'NOTIFY-' || current_setting('test.notify_booking'));
INSERT INTO public.refunds(id, booking_id, amount, currency, status)
VALUES (current_setting('test.notify_refund')::uuid, current_setting('test.notify_booking')::uuid, 10, 'TZS', 'pending');
INSERT INTO public.admin_case_assignments(case_type, case_id, assigned_to)
VALUES ('refund', current_setting('test.notify_refund')::uuid, current_setting('test.notify_admin2')::uuid);
UPDATE public.refunds SET status = 'failed' WHERE id = current_setting('test.notify_refund')::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('test.notify_admin1'), true);
DO $$
DECLARE denied boolean := false;
BEGIN
  IF (SELECT count(*) FROM public.admin_case_inbox(0, 50)
      WHERE case_id = current_setting('test.notify_refund')::uuid) <> 1 THEN
    RAISE EXCEPTION 'New refund was not delivered or owner-only status leaked';
  END IF;
  IF has_table_privilege('authenticated', 'public.admin_case_notifications', 'INSERT') THEN
    RAISE EXCEPTION 'Clients can forge notifications';
  END IF;
  BEGIN
    PERFORM public.mark_admin_case_notification_read((SELECT n.id FROM public.admin_case_notifications n LIMIT 1));
  EXCEPTION WHEN insufficient_privilege THEN denied := true;
  END;
  IF NOT denied THEN RAISE EXCEPTION 'Clients can directly read the notification table'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.notify_admin2'), true);
DO $$
DECLARE v_id bigint;
BEGIN
  IF (SELECT count(*) FROM public.admin_case_inbox(0, 50)
      WHERE case_id = current_setting('test.notify_refund')::uuid) <> 2 THEN
    RAISE EXCEPTION 'Assigned admin did not receive the status notification';
  END IF;
  SELECT notification_id INTO v_id FROM public.admin_case_inbox(0, 50)
    WHERE case_id = current_setting('test.notify_refund')::uuid AND event_type = 'status_changed';
  PERFORM public.mark_admin_case_notification_read(v_id);
  IF (SELECT read_at FROM public.admin_case_inbox(0, 50) WHERE notification_id = v_id) IS NULL THEN
    RAISE EXCEPTION 'Notification read state was not saved';
  END IF;
  PERFORM set_config('test.notify_other_id', v_id::text, true);
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.notify_admin1'), true);
DO $$ DECLARE denied boolean := false; BEGIN
  BEGIN PERFORM public.mark_admin_case_notification_read(current_setting('test.notify_other_id')::bigint);
  EXCEPTION WHEN raise_exception THEN denied := true; END;
  IF NOT denied THEN RAISE EXCEPTION 'Admin could mark another recipient notification'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub', current_setting('test.notify_user'), true);
DO $$ DECLARE denied boolean := false; BEGIN
  BEGIN PERFORM public.admin_case_inbox(0, 25);
  EXCEPTION WHEN raise_exception THEN denied := true; END;
  IF NOT denied THEN RAISE EXCEPTION 'Non-admin can access inbox'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
