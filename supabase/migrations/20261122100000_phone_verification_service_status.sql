-- Real phone delivery is not configured. No mock endpoint, challenge table, or
-- mechanism for changing payout eligibility is installed in production.
CREATE OR REPLACE FUNCTION public.phone_verification_service_status()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  RETURN jsonb_build_object(
    'status', 'unavailable',
    'reason', 'Phone verification is not configured',
    'mock_available', false
  );
END;
$$;
REVOKE ALL ON FUNCTION public.phone_verification_service_status() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.phone_verification_service_status() TO authenticated;
