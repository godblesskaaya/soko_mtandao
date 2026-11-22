-- Enforce adverse decision reasons on the server as well as in the UI.
ALTER FUNCTION public.set_kyc_status(uuid, text, text) RENAME TO set_kyc_status_unchecked;
REVOKE ALL ON FUNCTION public.set_kyc_status_unchecked(uuid, text, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.set_kyc_status(p_user_id uuid, p_status text, p_notes text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auth AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can review KYC';
  END IF;
  IF p_status IN ('rejected', 'suspended') AND NULLIF(trim(p_notes), '') IS NULL THEN
    RAISE EXCEPTION 'A reason is required for rejection or suspension';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.kyc_profiles WHERE user_id = p_user_id) THEN
    RAISE EXCEPTION 'KYC profile not found';
  END IF;
  PERFORM public.set_kyc_status_unchecked(p_user_id, p_status, p_notes);
END;
$$;
REVOKE ALL ON FUNCTION public.set_kyc_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_kyc_status(uuid, text, text) TO authenticated, service_role;

ALTER FUNCTION public.review_manager_application(uuid, text, text) RENAME TO review_manager_application_unchecked;
REVOKE ALL ON FUNCTION public.review_manager_application_unchecked(uuid, text, text) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.review_manager_application(p_application_id uuid, p_status text, p_review_notes text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auth AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can review manager applications';
  END IF;
  IF p_status = 'rejected' AND NULLIF(trim(p_review_notes), '') IS NULL THEN
    RAISE EXCEPTION 'A reason is required for rejection';
  END IF;
  RETURN public.review_manager_application_unchecked(p_application_id, p_status, p_review_notes);
END;
$$;
REVOKE ALL ON FUNCTION public.review_manager_application(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_manager_application(uuid, text, text) TO authenticated, service_role;
