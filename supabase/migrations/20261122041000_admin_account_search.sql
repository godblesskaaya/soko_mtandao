-- Expose only the identity fields needed for account controls to system admins.
CREATE OR REPLACE FUNCTION public.admin_search_accounts(
  p_query text DEFAULT '',
  p_offset integer DEFAULT 0,
  p_limit integer DEFAULT 26,
  p_frozen_only boolean DEFAULT false
)
RETURNS TABLE(user_id uuid, display_name text, email text, phone text, is_frozen boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_query text := trim(COALESCE(p_query, ''));
  v_pattern text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_system_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Only system admins can search accounts';
  END IF;
  -- Escape wildcard characters so a search term is interpreted literally.
  v_pattern := '%' || replace(replace(replace(v_query, E'\\', E'\\\\'), '%', E'\\%'), '_', E'\\_') || '%';
  RETURN QUERY
  SELECT u.id,
    COALESCE(NULLIF(trim(u.raw_user_meta_data ->> 'fullName'), ''),
             NULLIF(trim(concat_ws(' ', u.raw_user_meta_data ->> 'firstName', u.raw_user_meta_data ->> 'lastName')), ''),
             kp.legal_name, ''),
    COALESCE(u.email::text, ''), COALESCE(u.phone::text, ''),
    EXISTS (SELECT 1 FROM public.account_freezes af WHERE af.user_id = u.id AND af.is_active)
  FROM auth.users u
  LEFT JOIN public.kyc_profiles kp ON kp.user_id = u.id
  WHERE (v_query = '' OR u.id::text ILIKE v_pattern OR u.email ILIKE v_pattern
    OR u.phone ILIKE v_pattern OR kp.legal_name ILIKE v_pattern
    OR u.raw_user_meta_data ->> 'fullName' ILIKE v_pattern
    OR concat_ws(' ', u.raw_user_meta_data ->> 'firstName', u.raw_user_meta_data ->> 'lastName') ILIKE v_pattern)
    AND (NOT COALESCE(p_frozen_only, false) OR EXISTS (
      SELECT 1 FROM public.account_freezes af WHERE af.user_id = u.id AND af.is_active
    ))
  ORDER BY u.created_at DESC, u.id
  OFFSET greatest(COALESCE(p_offset, 0), 0)
  LIMIT least(greatest(COALESCE(p_limit, 26), 1), 100);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_search_accounts(text, integer, integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_search_accounts(text, integer, integer, boolean) TO authenticated, service_role;

-- Serialize changes per account and preserve the original freeze reason.
CREATE OR REPLACE FUNCTION public.set_account_freeze(p_user_id uuid, p_is_frozen boolean, p_reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_reason text := NULLIF(trim(p_reason), '');
  v_active boolean;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_system_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Only system admins can freeze accounts';
  END IF;
  IF p_is_frozen IS NULL OR v_reason IS NULL THEN
    RAISE EXCEPTION 'An action and reason are required';
  END IF;
  PERFORM 1 FROM auth.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Account not found'; END IF;
  SELECT EXISTS (SELECT 1 FROM public.account_freezes WHERE user_id = p_user_id AND is_active) INTO v_active;
  IF v_active = p_is_frozen THEN
    RAISE EXCEPTION 'Account status changed; refresh before trying again';
  END IF;
  IF p_is_frozen THEN
    INSERT INTO public.account_freezes(user_id, is_active, reason, set_by, started_at, updated_at)
    VALUES (p_user_id, true, v_reason, auth.uid(), now(), now());
  ELSE
    UPDATE public.account_freezes SET is_active = false, ended_at = now(), updated_at = now()
    WHERE user_id = p_user_id AND is_active;
  END IF;
  PERFORM public.log_audit_event(
    p_event_type => 'account_freeze_changed', p_entity_type => 'user',
    p_entity_id => p_user_id::text,
    p_payload => jsonb_build_object('is_frozen', p_is_frozen, 'reason', v_reason)
  );
END;
$$;
REVOKE ALL ON FUNCTION public.set_account_freeze(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_account_freeze(uuid, boolean, text) TO authenticated, service_role;

-- Only trusted server-side functions and the service role may write authoritative
-- audit events. Client telemetry is separately named and explicitly unverified.
REVOKE ALL ON FUNCTION public.log_audit_event(text, text, text, jsonb, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.log_audit_event(text, text, text, jsonb, uuid)
  TO service_role;

CREATE INDEX IF NOT EXISTS idx_audit_log_client_auth_rate
  ON public.audit_log(actor_user_id, created_at DESC)
  WHERE event_type LIKE 'client_reported_%';

CREATE OR REPLACE FUNCTION public.log_client_auth_event(p_event text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authenticated session required';
  END IF;
  IF p_event IS NULL OR p_event NOT IN ('signup_submitted', 'login_success', 'login_failed', 'logout') THEN
    RAISE EXCEPTION 'Unsupported client authentication event';
  END IF;
  -- Serialize the rate check so concurrent client calls cannot bypass it.
  PERFORM pg_advisory_xact_lock(hashtextextended('client_auth:' || auth.uid()::text, 0));
  IF (SELECT count(*) FROM public.audit_log
      WHERE actor_user_id = auth.uid()
        AND event_type LIKE 'client_reported_%'
        AND created_at >= now() - interval '1 minute') >= 10 THEN
    RETURN;
  END IF;
  PERFORM public.log_audit_event(
    p_event_type => 'client_reported_' || p_event,
    p_entity_type => 'auth_client_report',
    p_entity_id => NULL,
    p_payload => jsonb_build_object('unverified', true),
    p_actor_user_id => auth.uid()
  );
END;
$$;
REVOKE ALL ON FUNCTION public.log_client_auth_event(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.log_client_auth_event(text) TO authenticated;

-- Onboarding writes go through SECURITY DEFINER RPCs; direct table updates let
-- applicants approve themselves or alter reviewer-owned fields.
REVOKE INSERT, UPDATE, DELETE ON public.kyc_profiles FROM PUBLIC, anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.operator_applications FROM PUBLIC, anon, authenticated;
