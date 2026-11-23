-- Personal manager access is separate from any property's due diligence.
BEGIN;
CREATE TABLE public.manager_access_applications (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'submitted' CHECK (status IN ('submitted','under_review','approved','rejected')),
  notes text, reviewed_by uuid REFERENCES auth.users(id), reviewed_at timestamptz,
  submitted_at timestamptz NOT NULL DEFAULT now(), version bigint NOT NULL DEFAULT 1
);
ALTER TABLE public.manager_access_applications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.manager_access_applications FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.get_manager_access_application()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE r public.manager_access_applications%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  SELECT * INTO r FROM public.manager_access_applications WHERE user_id=auth.uid();
  IF NOT FOUND THEN RETURN NULL; END IF;
  RETURN jsonb_build_object('status',r.status,'notes',r.notes,'version',r.version,'submitted_at',r.submitted_at);
END; $$;

CREATE FUNCTION public.submit_manager_access_application()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,auth,pg_temp AS $$
DECLARE v_user uuid:=auth.uid(); v_kyc text; v_name text; v_surname text;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF public.user_has_role(v_user,'hotel_admin') THEN RETURN; END IF;
  SELECT raw_user_meta_data->>'firstName',raw_user_meta_data->>'lastName'
    INTO v_name,v_surname FROM auth.users WHERE id=v_user;
  IF NULLIF(trim(v_name),'') IS NULL OR NULLIF(trim(v_surname),'') IS NULL THEN RAISE EXCEPTION 'Complete your manager profile before submitting'; END IF;
  SELECT status INTO v_kyc FROM public.kyc_profiles WHERE user_id=v_user;
  IF v_kyc IS NULL OR v_kyc NOT IN ('submitted','approved') THEN RAISE EXCEPTION 'Submit your identity information before applying'; END IF;
  PERFORM public.ensure_account_profile(v_user);
  INSERT INTO public.manager_access_applications(user_id) VALUES(v_user)
  ON CONFLICT(user_id) DO UPDATE SET status='submitted',notes=NULL,reviewed_by=NULL,reviewed_at=NULL,submitted_at=now(),version=public.manager_access_applications.version+1
  WHERE public.manager_access_applications.status='rejected';
  UPDATE public.account_profiles SET selected_onboarding_path='manage_hotel',has_seen_onboarding=true,onboarding_status='in_progress',onboarding_step='manager_access_review' WHERE user_id=v_user;
  PERFORM public.log_audit_event(p_event_type=>'manager_access_submitted',p_entity_type=>'user',p_entity_id=>v_user::text);
END; $$;

CREATE FUNCTION public.list_manager_access_applications(p_offset integer DEFAULT 0,p_limit integer DEFAULT 25)
RETURNS TABLE(user_id uuid,status text,notes text,submitted_at timestamptz,version bigint,legal_name text,kyc_status text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()),false) THEN RAISE EXCEPTION 'Only system admins can review manager access'; END IF;
  IF p_offset IS NULL OR p_offset<0 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;
  RETURN QUERY SELECT a.user_id,a.status,a.notes,a.submitted_at,a.version,k.legal_name,k.status FROM public.manager_access_applications a LEFT JOIN public.kyc_profiles k ON k.user_id=a.user_id ORDER BY a.submitted_at DESC,a.user_id OFFSET p_offset LIMIT p_limit;
END; $$;

CREATE FUNCTION public.review_manager_access_application(p_user_id uuid,p_status text,p_notes text,p_expected_version bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE r public.manager_access_applications%ROWTYPE; v_kyc text;
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()),false) THEN RAISE EXCEPTION 'Only system admins can review manager access'; END IF;
  IF p_status IS NULL OR p_status NOT IN ('under_review','approved','rejected') THEN RAISE EXCEPTION 'Invalid decision'; END IF;
  IF p_status='rejected' AND NULLIF(trim(p_notes),'') IS NULL THEN RAISE EXCEPTION 'A reason is required'; END IF;
  SELECT * INTO r FROM public.manager_access_applications WHERE user_id=p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Application not found'; END IF;
  IF p_expected_version IS NULL OR p_expected_version<>r.version THEN RAISE EXCEPTION 'Application changed; refresh before reviewing'; END IF;
  IF r.status NOT IN ('submitted','under_review') THEN RAISE EXCEPTION 'Application is already decided'; END IF;
  IF p_status='approved' THEN
    SELECT status INTO v_kyc FROM public.kyc_profiles WHERE user_id=p_user_id;
    IF v_kyc IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'Approve manager KYC before granting access'; END IF;
    PERFORM public.grant_user_role(p_user_id,'hotel_admin');
    UPDATE public.account_profiles SET active_persona='hotel_admin',onboarding_status='completed',onboarding_step='done' WHERE user_id=p_user_id;
  END IF;
  UPDATE public.manager_access_applications SET status=p_status,notes=NULLIF(trim(p_notes),''),reviewed_by=auth.uid(),reviewed_at=now(),version=version+1 WHERE user_id=p_user_id;
  PERFORM public.log_audit_event(p_event_type=>'manager_access_reviewed',p_entity_type=>'user',p_entity_id=>p_user_id::text,p_payload=>jsonb_build_object('status',p_status,'notes',p_notes));
END; $$;
REVOKE ALL ON FUNCTION public.get_manager_access_application() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.submit_manager_access_application() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.list_manager_access_applications(integer,integer) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.review_manager_access_application(uuid,text,text,bigint) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_manager_access_application(),public.submit_manager_access_application(),public.list_manager_access_applications(integer,integer),public.review_manager_access_application(uuid,text,text,bigint) TO authenticated;
COMMIT;
