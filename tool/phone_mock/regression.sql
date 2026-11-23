-- Run only after installing tool/phone_mock/fixture.sql in an
-- isolated database named soko_phone_mock_test. All changes are rolled back.
BEGIN;
SELECT set_config('test.phone_user', gen_random_uuid()::text, true),
       set_config('test.phone_other', gen_random_uuid()::text, true);
INSERT INTO public.kyc_profiles(user_id, phone_verified)
VALUES (current_setting('test.phone_user')::uuid, false);
DO $$ BEGIN
  IF current_database() <> 'soko_phone_mock_test' THEN RAISE EXCEPTION 'Wrong database'; END IF;
  IF has_table_privilege('authenticated', 'phone_mock_private.challenges', 'SELECT') THEN
    RAISE EXCEPTION 'Client can read challenge table';
  END IF;
  IF has_function_privilege('anon', 'public.phone_mock_read_code(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous mock access';
  END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('test.phone_user'), true);
DO $$
DECLARE v_result jsonb; v_code text; v_id uuid; v_denied boolean := false;
BEGIN
  IF public.phone_verification_service_status()->>'status' <> 'unavailable' THEN
    RAISE EXCEPTION 'Production service must remain unavailable';
  END IF;
  v_result := public.phone_mock_start('+255700000001', 'onboarding');
  IF v_result->>'status' <> 'pending' THEN RAISE EXCEPTION 'Start failed'; END IF;
  v_id := (v_result->>'challenge_id')::uuid;
  PERFORM set_config('test.phone_challenge', v_id::text, true);
  v_code := public.phone_mock_read_code(v_id)->>'code';
  IF v_code !~ '^[0-9]{6}$' THEN RAISE EXCEPTION 'Invalid mock code shape'; END IF;
  IF public.phone_mock_resend(v_id)->>'status' <> 'throttled' THEN RAISE EXCEPTION 'Resend cooldown missing'; END IF;
  IF public.phone_mock_start('+255700000001', 'onboarding')->>'status' <> 'throttled' THEN
    RAISE EXCEPTION 'Start cooldown missing';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', current_setting('test.phone_other'), true);
  BEGIN PERFORM public.phone_mock_read_code(v_id); EXCEPTION WHEN OTHERS THEN v_denied := true; END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Cross-user code access allowed'; END IF;
  v_denied := false;
  BEGIN PERFORM public.phone_mock_verify(v_id, v_code); EXCEPTION WHEN OTHERS THEN v_denied := true; END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Cross-user verify allowed'; END IF;
  PERFORM set_config('request.jwt.claim.sub', current_setting('test.phone_user'), true);
  IF public.phone_mock_verify(v_id, CASE v_code WHEN '000000' THEN '000001' ELSE '000000' END)->>'status' <> 'invalid' THEN
    RAISE EXCEPTION 'Wrong code accepted';
  END IF;
  IF public.phone_mock_verify(v_id, v_code)->>'status' <> 'verified' THEN RAISE EXCEPTION 'Correct code rejected'; END IF;
  IF public.phone_mock_verify(v_id, v_code)->>'status' <> 'used' THEN RAISE EXCEPTION 'Replay accepted'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
  IF (SELECT phone_verified FROM public.kyc_profiles WHERE user_id = current_setting('test.phone_user')::uuid) THEN
    RAISE EXCEPTION 'Mock changed payout eligibility';
  END IF;
  UPDATE phone_mock_private.challenges SET resend_after = now() - interval '1 second',
    status = 'pending', expires_at = now() + interval '5 minutes', attempts = 0
    WHERE user_id = current_setting('test.phone_user')::uuid;
END $$;
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_id uuid := current_setting('test.phone_challenge')::uuid; v_code text; v_result jsonb;
BEGIN
  v_result := public.phone_mock_resend(v_id);
  IF v_result->>'status' <> 'pending' THEN RAISE EXCEPTION 'Resend failed'; END IF;
  v_code := public.phone_mock_read_code(v_id)->>'code';
  FOR i IN 1..5 LOOP
    v_result := public.phone_mock_verify(v_id, CASE v_code WHEN '000000' THEN '000001' ELSE '000000' END);
  END LOOP;
  IF v_result->>'status' <> 'locked' THEN RAISE EXCEPTION 'Attempt lock missing'; END IF;
  IF public.phone_mock_start('+255700000002', 'onboarding')->>'status' <> 'locked' THEN
    RAISE EXCEPTION 'Changing number bypassed lock';
  END IF;
END $$;
RESET ROLE;
UPDATE phone_mock_private.challenges SET locked_until = NULL, attempts = 0,
  status = 'pending', expires_at = now() - interval '1 second',
  resend_after = now() - interval '1 second'
WHERE user_id = current_setting('test.phone_user')::uuid;
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_id uuid := current_setting('test.phone_challenge')::uuid;
BEGIN
  IF public.phone_mock_verify(v_id, '123456')->>'status' <> 'expired' THEN RAISE EXCEPTION 'Expired challenge accepted'; END IF;
  IF public.phone_mock_resend(v_id)->>'status' <> 'expired' THEN RAISE EXCEPTION 'Expired challenge resent'; END IF;
END $$;
DO $$
DECLARE v_new jsonb; v_id uuid; v_denied boolean := false;
BEGIN
  v_new := public.phone_mock_start('+255700000001', 'onboarding');
  IF v_new->>'status' <> 'pending' THEN RAISE EXCEPTION 'Restart after expiry failed'; END IF;
  v_id := (v_new->>'challenge_id')::uuid;
  IF public.phone_mock_start('+255700000002', 'onboarding')->>'status' <> 'throttled' THEN
    RAISE EXCEPTION 'Changing number bypassed send cooldown';
  END IF;
  IF public.phone_mock_status(v_id)->>'status' <> 'invalidated' THEN
    RAISE EXCEPTION 'Changing phone did not invalidate the challenge';
  END IF;
  BEGIN PERFORM public.phone_mock_read_code(v_id); EXCEPTION WHEN OTHERS THEN v_denied := true; END;
  IF NOT v_denied THEN RAISE EXCEPTION 'Invalidated code still accessible'; END IF;
END $$;
ROLLBACK;
