-- Serialize dispute decisions and reject decisions based on an outdated view.
CREATE OR REPLACE FUNCTION public.admin_review_dispute(
  p_dispute_id uuid, p_status text, p_admin_notes text,
  p_expected_updated_at timestamptz
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_updated_at timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can review disputes';
  END IF;
  SELECT d.updated_at INTO v_updated_at
  FROM public.disputes d WHERE d.id = p_dispute_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Dispute not found'; END IF;
  IF p_expected_updated_at IS NULL OR v_updated_at IS DISTINCT FROM p_expected_updated_at THEN
    RAISE EXCEPTION 'Dispute changed since it was loaded. Refresh and review it again.';
  END IF;
  PERFORM public.set_dispute_status(p_dispute_id, p_status, p_admin_notes);
END;
$$;

-- Prevent client-side bypass of the checked operation and its reason validation.
REVOKE EXECUTE ON FUNCTION public.set_dispute_status(uuid, text, text) FROM PUBLIC, anon, authenticated;
REVOKE UPDATE ON public.disputes FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_review_dispute(uuid, text, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_dispute(uuid, text, text, timestamptz) TO authenticated;
