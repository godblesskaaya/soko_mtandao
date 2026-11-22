-- Separate count requests keep each dashboard destination available on failure.
CREATE OR REPLACE FUNCTION public.admin_dashboard_count(p_metric text)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE v_count bigint;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_system_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Only system admins can view admin metrics';
  END IF;
  CASE p_metric
    WHEN 'kyc' THEN SELECT count(*) INTO v_count FROM public.kyc_profiles WHERE status IN ('submitted', 'pending');
    WHEN 'applications' THEN SELECT count(*) INTO v_count FROM public.operator_applications WHERE status IN ('submitted', 'under_review');
    WHEN 'payouts' THEN SELECT count(*) INTO v_count FROM public.hotel_payout_accounts WHERE verification_status = 'pending';
    WHEN 'disputes' THEN SELECT count(*) INTO v_count FROM public.disputes WHERE status IN ('submitted', 'under_review');
    WHEN 'freezes' THEN SELECT count(*) INTO v_count FROM public.account_freezes WHERE is_active = true;
    WHEN 'refund_breaches' THEN SELECT count(*) INTO v_count FROM public.refund_sla_tracker_view WHERE is_breached = true;
    WHEN 'investigations' THEN SELECT count(*) INTO v_count FROM public.admin_investigation_queue_view;
    ELSE RAISE EXCEPTION 'Unknown admin metric';
  END CASE;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_dashboard_count(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_dashboard_count(text) TO authenticated;
