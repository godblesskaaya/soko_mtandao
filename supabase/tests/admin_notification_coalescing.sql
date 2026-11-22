-- Run after migrations on a disposable Supabase database using psql -v ON_ERROR_STOP=1.
-- A repeated dispute remains in the queue but coalesces into one unread alert
-- per admin and booking. A fresh alert is allowed after the prior one is read.
BEGIN;
SELECT set_config('test.coalesce_admin', gen_random_uuid()::text, true),
       set_config('test.coalesce_booking', gen_random_uuid()::text, true);
INSERT INTO auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, is_super_admin, created_at, updated_at,
  is_sso_user, is_anonymous)
VALUES (current_setting('test.coalesce_admin')::uuid, 'authenticated', 'authenticated',
  current_setting('test.coalesce_admin') || '@coalesce-test.invalid', '', now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
  false, now(), now(), false, false);
INSERT INTO public.user_roles(user_id, role_id)
SELECT current_setting('test.coalesce_admin')::uuid, id FROM public.roles WHERE name = 'system_admin';
INSERT INTO public.bookings(id, ticket_number)
VALUES (current_setting('test.coalesce_booking')::uuid, 'COALESCE-' || current_setting('test.coalesce_booking'));
INSERT INTO public.disputes(booking_id, ticket_number, description)
SELECT current_setting('test.coalesce_booking')::uuid, 'COALESCE-' || current_setting('test.coalesce_booking'), 'Submission ' || n
FROM generate_series(1, 10) n;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('test.coalesce_admin'), true);
DO $$ DECLARE v_id bigint; BEGIN
  IF (SELECT count(*) FROM public.admin_case_inbox(0, 50) n
      JOIN public.disputes d ON d.id = n.case_id
      WHERE n.case_type = 'dispute' AND d.booking_id = current_setting('test.coalesce_booking')::uuid) <> 1 THEN
    RAISE EXCEPTION 'Duplicate unread notifications were not coalesced';
  END IF;
  SELECT n.notification_id INTO v_id FROM public.admin_case_inbox(0, 50) n
    JOIN public.disputes d ON d.id = n.case_id
    WHERE n.case_type = 'dispute' AND d.booking_id = current_setting('test.coalesce_booking')::uuid;
  PERFORM public.mark_admin_case_notification_read(v_id);
END $$;
RESET ROLE;
INSERT INTO public.disputes(booking_id, ticket_number, description)
VALUES (current_setting('test.coalesce_booking')::uuid, 'COALESCE-' || current_setting('test.coalesce_booking'), 'Later submission');
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  IF (SELECT count(*) FROM public.admin_case_inbox(0, 50) n
      JOIN public.disputes d ON d.id = n.case_id
      WHERE n.case_type = 'dispute' AND d.booking_id = current_setting('test.coalesce_booking')::uuid) <> 2 THEN
    RAISE EXCEPTION 'A new unread alert was not generated after the previous alert was read';
  END IF;
END $$;
ROLLBACK;
