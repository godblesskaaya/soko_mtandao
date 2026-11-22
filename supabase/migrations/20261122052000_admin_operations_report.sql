-- A current-workload snapshot, without personally identifying data. Reuses
-- the dashboard's definitions so the report and dashboard cannot drift.
BEGIN;
CREATE OR REPLACE FUNCTION public.admin_operations_report()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can view operations reports';
  END IF;
  RETURN jsonb_build_object(
    'generated_at', now(),
    'kyc', public.admin_dashboard_count('kyc'),
    'applications', public.admin_dashboard_count('applications'),
    'payouts', public.admin_dashboard_count('payouts'),
    'disputes', public.admin_dashboard_count('disputes'),
    'freezes', public.admin_dashboard_count('freezes'),
    'refund_breaches', public.admin_dashboard_count('refund_breaches'),
    'investigations', public.admin_dashboard_count('investigations')
  );
END;
$$;
REVOKE ALL ON FUNCTION public.admin_operations_report() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_operations_report() TO authenticated;
COMMIT;
