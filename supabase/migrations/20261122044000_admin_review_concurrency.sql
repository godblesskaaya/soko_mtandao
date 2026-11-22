-- Prevent a stale review from overwriting a more recent submission or decision.
CREATE OR REPLACE FUNCTION public.admin_review_kyc(
  p_user_id uuid, p_status text, p_notes text, p_expected_updated_at timestamptz
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_updated_at timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can review KYC';
  END IF;
  SELECT k.updated_at INTO v_updated_at
  FROM public.kyc_profiles k WHERE k.user_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'KYC profile not found'; END IF;
  IF p_expected_updated_at IS NULL OR v_updated_at IS DISTINCT FROM p_expected_updated_at THEN
    RAISE EXCEPTION 'KYC profile changed since it was loaded. Refresh and review it again.';
  END IF;
  PERFORM public.set_kyc_status(p_user_id, p_status, p_notes);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_manager_application(
  p_application_id uuid, p_status text, p_review_notes text,
  p_expected_updated_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_updated_at timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can review manager applications';
  END IF;
  SELECT a.updated_at INTO v_updated_at
  FROM public.operator_applications a WHERE a.id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Manager application not found'; END IF;
  IF p_expected_updated_at IS NULL OR v_updated_at IS DISTINCT FROM p_expected_updated_at THEN
    RAISE EXCEPTION 'Manager application changed since it was loaded. Refresh and review it again.';
  END IF;
  RETURN public.review_manager_application(p_application_id, p_status, p_review_notes);
END;
$$;

-- Only the guarded entry points are available to authenticated clients.
REVOKE EXECUTE ON FUNCTION public.set_kyc_status(uuid, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.review_manager_application(uuid, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_review_kyc(uuid, text, text, timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_review_manager_application(uuid, text, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_kyc(uuid, text, text, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_manager_application(uuid, text, text, timestamptz) TO authenticated;
