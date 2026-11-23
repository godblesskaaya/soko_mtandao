-- Legacy application endpoints remain callable for approved managers, but
-- property work cannot precede personal manager approval.
BEGIN;
ALTER FUNCTION public.save_manager_application_draft(jsonb) RENAME TO save_manager_application_draft_unchecked;
REVOKE ALL ON FUNCTION public.save_manager_application_draft_unchecked(jsonb) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.save_manager_application_draft(p_hotel_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT (COALESCE(public.user_has_role(auth.uid(),'hotel_admin'),false)
    OR COALESCE(public.is_system_admin(auth.uid()),false)) THEN
    RAISE EXCEPTION 'Manager access must be approved before adding a property';
  END IF;
  RETURN public.save_manager_application_draft_unchecked(p_hotel_payload);
END; $$;
REVOKE ALL ON FUNCTION public.save_manager_application_draft(jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.save_manager_application_draft(jsonb) TO authenticated,service_role;

ALTER FUNCTION public.submit_manager_application(jsonb) RENAME TO submit_manager_application_unchecked;
REVOKE ALL ON FUNCTION public.submit_manager_application_unchecked(jsonb) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.submit_manager_application(p_hotel_payload jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT (COALESCE(public.user_has_role(auth.uid(),'hotel_admin'),false)
    OR COALESCE(public.is_system_admin(auth.uid()),false)) THEN
    RAISE EXCEPTION 'Manager access must be approved before adding a property';
  END IF;
  RETURN public.submit_manager_application_unchecked(p_hotel_payload);
END; $$;
REVOKE ALL ON FUNCTION public.submit_manager_application(jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.submit_manager_application(jsonb) TO authenticated,service_role;
COMMIT;
