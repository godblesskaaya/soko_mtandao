-- TEST-ONLY FIXTURE. This file is deliberately outside supabase/migrations.
-- Install only in an isolated, synthetic database with this exact name.
-- It contains simulated codes in plaintext solely to allow test autofill.
DO $$
BEGIN
  IF current_database() <> 'soko_phone_mock_test' THEN
    RAISE EXCEPTION 'Phone mock fixture requires isolated soko_phone_mock_test database';
  END IF;
END;
$$;

CREATE SCHEMA IF NOT EXISTS phone_mock_private;
REVOKE ALL ON SCHEMA phone_mock_private FROM PUBLIC, anon, authenticated;
CREATE TABLE phone_mock_private.challenges (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  purpose text NOT NULL CHECK (purpose = 'onboarding'),
  phone text NOT NULL,
  code text NOT NULL,
  status text NOT NULL CHECK (status IN ('pending', 'verified', 'invalidated')),
  expires_at timestamptz NOT NULL,
  resend_after timestamptz NOT NULL,
  attempts integer NOT NULL DEFAULT 0,
  locked_until timestamptz,
  PRIMARY KEY (user_id, purpose),
  UNIQUE (id)
);
REVOKE ALL ON phone_mock_private.challenges FROM PUBLIC, anon, authenticated;

-- Every operation rechecks the database identity and authenticated principal.
CREATE FUNCTION phone_mock_private.require_test_user()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE v_user uuid;
BEGIN
  IF current_database() <> 'soko_phone_mock_test' THEN
    RAISE EXCEPTION 'Mock verification is unavailable';
  END IF;
  v_user := auth.uid();
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  RETURN v_user;
END;
$$;
REVOKE ALL ON FUNCTION phone_mock_private.require_test_user() FROM PUBLIC, anon, authenticated;

CREATE FUNCTION phone_mock_private.new_code()
RETURNS text LANGUAGE sql VOLATILE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
  SELECT lpad(((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))::bit(32)::bigint % 1000000)::text), 6, '0');
$$;
REVOKE ALL ON FUNCTION phone_mock_private.new_code() FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.phone_mock_start(p_phone text, p_purpose text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_user uuid := phone_mock_private.require_test_user();
  v_row phone_mock_private.challenges%ROWTYPE;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF p_phone IS NULL OR p_phone !~ '^\+[1-9][0-9]{7,14}$' OR p_purpose IS DISTINCT FROM 'onboarding' THEN
    RAISE EXCEPTION 'Provide an E.164 phone number and valid purpose';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('phone-mock:' || v_user::text, 0));
  SELECT * INTO v_row FROM phone_mock_private.challenges
    WHERE user_id = v_user AND purpose = p_purpose FOR UPDATE;
  IF FOUND THEN
    IF v_row.locked_until IS NOT NULL AND v_row.locked_until > v_now THEN
      RETURN jsonb_build_object('status', 'locked', 'resend_after', v_row.locked_until);
    END IF;
    IF v_row.resend_after > v_now THEN
      IF v_row.phone <> p_phone THEN
        UPDATE phone_mock_private.challenges SET status = 'invalidated'
          WHERE user_id = v_user AND purpose = p_purpose;
      END IF;
      RETURN jsonb_build_object('status', 'throttled', 'resend_after', v_row.resend_after);
    END IF;
  END IF;
  INSERT INTO phone_mock_private.challenges
    (user_id, purpose, phone, code, status, expires_at, resend_after, attempts, locked_until)
    VALUES (v_user, p_purpose, p_phone, phone_mock_private.new_code(), 'pending',
      v_now + interval '5 minutes', v_now + interval '60 seconds',
      CASE WHEN v_row.locked_until IS NOT NULL AND v_row.locked_until <= v_now THEN 0 ELSE coalesce(v_row.attempts, 0) END,
      NULL)
  ON CONFLICT (user_id, purpose) DO UPDATE SET id = gen_random_uuid(),
    phone = EXCLUDED.phone, code = EXCLUDED.code, status = 'pending',
    expires_at = EXCLUDED.expires_at, resend_after = EXCLUDED.resend_after,
    attempts = EXCLUDED.attempts, locked_until = NULL
  RETURNING * INTO v_row;
  RETURN jsonb_build_object('challenge_id', v_row.id, 'status', 'pending',
    'expires_at', v_row.expires_at, 'resend_after', v_row.resend_after);
END;
$$;

CREATE FUNCTION public.phone_mock_resend(p_challenge_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_user uuid := phone_mock_private.require_test_user();
  v_row phone_mock_private.challenges%ROWTYPE;
  v_now timestamptz := clock_timestamp();
BEGIN
  SELECT * INTO v_row FROM phone_mock_private.challenges
    WHERE id = p_challenge_id AND user_id = v_user FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Challenge unavailable'; END IF;
  IF v_row.locked_until IS NOT NULL AND v_row.locked_until > v_now THEN
    RETURN jsonb_build_object('status', 'locked', 'resend_after', v_row.locked_until);
  END IF;
  IF v_row.status <> 'pending' THEN RETURN jsonb_build_object('status', 'used'); END IF;
  IF v_row.expires_at <= v_now THEN RETURN jsonb_build_object('status', 'expired'); END IF;
  IF v_row.resend_after > v_now THEN
    RETURN jsonb_build_object('status', 'throttled', 'resend_after', v_row.resend_after);
  END IF;
  UPDATE phone_mock_private.challenges SET code = phone_mock_private.new_code(),
    expires_at = v_now + interval '5 minutes', resend_after = v_now + interval '60 seconds'
    WHERE user_id = v_user AND purpose = v_row.purpose RETURNING * INTO v_row;
  RETURN jsonb_build_object('challenge_id', v_row.id, 'status', 'pending',
    'expires_at', v_row.expires_at, 'resend_after', v_row.resend_after);
END;
$$;

CREATE FUNCTION public.phone_mock_read_code(p_challenge_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE v_user uuid := phone_mock_private.require_test_user(); v_code text;
BEGIN
  SELECT code INTO v_code FROM phone_mock_private.challenges
    WHERE id = p_challenge_id AND user_id = v_user AND status = 'pending'
      AND expires_at > clock_timestamp() AND (locked_until IS NULL OR locked_until <= clock_timestamp());
  IF NOT FOUND THEN RAISE EXCEPTION 'Challenge unavailable'; END IF;
  RETURN jsonb_build_object('code', v_code);
END;
$$;

CREATE FUNCTION public.phone_mock_verify(p_challenge_id uuid, p_code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_user uuid := phone_mock_private.require_test_user();
  v_row phone_mock_private.challenges%ROWTYPE;
  v_now timestamptz := clock_timestamp();
BEGIN
  SELECT * INTO v_row FROM phone_mock_private.challenges
    WHERE id = p_challenge_id AND user_id = v_user FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Challenge unavailable'; END IF;
  IF v_row.locked_until IS NOT NULL AND v_row.locked_until > v_now THEN
    RETURN jsonb_build_object('status', 'locked');
  END IF;
  IF v_row.status <> 'pending' THEN RETURN jsonb_build_object('status', 'used'); END IF;
  IF v_row.expires_at <= v_now THEN RETURN jsonb_build_object('status', 'expired'); END IF;
  IF p_code IS NULL OR p_code <> v_row.code THEN
    UPDATE phone_mock_private.challenges SET attempts = attempts + 1,
      locked_until = CASE WHEN attempts + 1 >= 5 THEN v_now + interval '15 minutes' ELSE NULL END
      WHERE user_id = v_user AND purpose = v_row.purpose RETURNING * INTO v_row;
    RETURN jsonb_build_object('status', CASE WHEN v_row.attempts >= 5 THEN 'locked' ELSE 'invalid' END);
  END IF;
  UPDATE phone_mock_private.challenges SET status = 'verified'
    WHERE user_id = v_user AND purpose = v_row.purpose;
  -- Deliberately no update to kyc_profiles.phone_verified or payout facts.
  RETURN jsonb_build_object('status', 'verified', 'evidence_type', 'mock');
END;
$$;

CREATE FUNCTION public.phone_mock_status(p_challenge_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE v_user uuid := phone_mock_private.require_test_user(); v_row phone_mock_private.challenges%ROWTYPE;
BEGIN
  SELECT * INTO v_row FROM phone_mock_private.challenges WHERE id = p_challenge_id AND user_id = v_user;
  IF NOT FOUND THEN RAISE EXCEPTION 'Challenge unavailable'; END IF;
  RETURN jsonb_build_object('challenge_id', v_row.id,
    'status', CASE WHEN v_row.locked_until IS NOT NULL AND v_row.locked_until > now() THEN 'locked'
      WHEN v_row.status = 'pending' AND v_row.expires_at <= now() THEN 'expired'
      ELSE v_row.status END,
    'expires_at', v_row.expires_at, 'resend_after', v_row.resend_after);
END;
$$;

REVOKE ALL ON FUNCTION public.phone_mock_start(text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.phone_mock_resend(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.phone_mock_read_code(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.phone_mock_verify(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.phone_mock_status(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.phone_mock_start(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.phone_mock_resend(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.phone_mock_read_code(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.phone_mock_verify(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.phone_mock_status(uuid) TO authenticated;
