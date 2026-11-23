-- Private, resumable evidence for property/management authority. This adds no
-- new publication or payout capability and preserves existing entitlements.
BEGIN;
CREATE TABLE public.operator_authority_evidence (
  id uuid PRIMARY KEY,
  application_id uuid NOT NULL REFERENCES public.operator_applications(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  object_path text NOT NULL UNIQUE,
  evidence_type text NOT NULL CHECK (evidence_type IN ('property_authority', 'business')),
  state text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'attached')),
  created_at timestamptz NOT NULL DEFAULT now(),
  attached_at timestamptz
);
ALTER TABLE public.operator_authority_evidence ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.operator_authority_evidence FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.begin_operator_authority_evidence(p_application_id uuid, p_request_id uuid, p_evidence_type text, p_extension text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_user uuid := auth.uid(); v_owner uuid; v_row public.operator_authority_evidence%ROWTYPE; v_path text;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF p_request_id IS NULL OR p_evidence_type IS NULL OR p_evidence_type NOT IN ('property_authority', 'business') OR p_extension IS NULL OR p_extension NOT IN ('jpg','png','webp','pdf') THEN
    RAISE EXCEPTION 'Invalid evidence request';
  END IF;
  SELECT a.user_id INTO v_owner FROM public.operator_applications a WHERE a.id = p_application_id;
  IF NOT FOUND OR v_owner <> v_user THEN RAISE EXCEPTION 'Not permitted'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.operator_due_diligence WHERE application_id = p_application_id) THEN
    RAISE EXCEPTION 'Save ownership details before adding evidence';
  END IF;
  v_path := v_user::text || '/authority/' || p_request_id::text || '.' || p_extension;
  INSERT INTO public.operator_authority_evidence(id, application_id, user_id, object_path, evidence_type)
  VALUES(p_request_id, p_application_id, v_user, v_path, p_evidence_type)
  ON CONFLICT (id) DO NOTHING;
  SELECT * INTO v_row FROM public.operator_authority_evidence WHERE id = p_request_id AND user_id = v_user;
  IF NOT FOUND OR v_row.application_id <> p_application_id OR v_row.object_path <> v_path OR v_row.evidence_type <> p_evidence_type THEN
    RAISE EXCEPTION 'Evidence request already belongs to another upload';
  END IF;
  RETURN jsonb_build_object('id', v_row.id, 'object_path', v_row.object_path, 'state', v_row.state);
END; $$;

CREATE FUNCTION public.attach_operator_authority_evidence(p_evidence_id uuid, p_expected_version bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_user uuid := auth.uid(); v_row public.operator_authority_evidence%ROWTYPE; v_owner uuid; v_version bigint;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  SELECT * INTO v_row FROM public.operator_authority_evidence WHERE id = p_evidence_id AND user_id = v_user;
  IF NOT FOUND THEN RAISE EXCEPTION 'Evidence not found'; END IF;
  SELECT user_id INTO v_owner FROM public.operator_applications WHERE id = v_row.application_id FOR UPDATE;
  IF NOT FOUND OR v_owner <> v_user THEN RAISE EXCEPTION 'Not permitted'; END IF;
  SELECT version INTO v_version FROM public.operator_due_diligence WHERE application_id = v_row.application_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Declaration not found'; END IF;
  SELECT * INTO v_row FROM public.operator_authority_evidence WHERE id = p_evidence_id FOR UPDATE;
  IF v_row.state = 'attached' THEN RETURN jsonb_build_object('state', 'attached', 'version', v_version); END IF;
  IF p_expected_version IS NULL OR p_expected_version <> v_version THEN RAISE EXCEPTION 'Declaration changed; refresh before attaching evidence'; END IF;
  PERFORM 1 FROM storage.objects WHERE bucket_id = 'kyc-documents' AND name = v_row.object_path FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Evidence upload not found'; END IF;
  UPDATE public.operator_authority_evidence SET state = 'attached', attached_at = now() WHERE id = p_evidence_id;
  UPDATE public.operator_due_diligence SET status = 'requires_review', applicant_message = NULL, review_method = NULL,
    review_evidence_reference = NULL, internal_notes = NULL, reviewed_by = NULL, reviewed_at = NULL,
    version = version + 1, updated_at = now() WHERE application_id = v_row.application_id RETURNING version INTO v_version;
  PERFORM public.log_audit_event(p_event_type => 'operator_evidence_attached', p_entity_type => 'operator_application',
    p_entity_id => v_row.application_id::text, p_payload => jsonb_build_object('evidence_type', v_row.evidence_type));
  RETURN jsonb_build_object('state', 'attached', 'version', v_version);
END; $$;

CREATE FUNCTION public.get_operator_authority_evidence(p_application_id uuid)
RETURNS TABLE(id uuid, evidence_type text, object_path text, attached_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_user uuid := auth.uid(); v_owner uuid;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  SELECT a.user_id INTO v_owner FROM public.operator_applications a WHERE a.id = p_application_id;
  IF NOT FOUND OR (v_owner <> v_user AND NOT COALESCE(public.is_system_admin(v_user), false)) THEN RAISE EXCEPTION 'Not permitted'; END IF;
  RETURN QUERY SELECT e.id, e.evidence_type, e.object_path, e.attached_at FROM public.operator_authority_evidence e
    WHERE e.application_id = p_application_id AND e.state = 'attached' ORDER BY e.attached_at DESC, e.id;
END; $$;

CREATE FUNCTION public.operator_evidence_is_attached(p_path text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.operator_authority_evidence e WHERE e.object_path = p_path
      AND (e.user_id = auth.uid() OR public.is_system_admin(auth.uid()))
  );
$$;
DROP POLICY IF EXISTS kyc_documents_storage_delete_own_or_admin ON storage.objects;
CREATE POLICY kyc_documents_storage_delete_own_or_admin ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'kyc-documents' AND (
  public.is_system_admin(auth.uid()) OR (
    (storage.foldername(name))[1] = auth.uid()::text
    AND NOT EXISTS (SELECT 1 FROM public.kyc_documents kd WHERE kd.document_url = storage.objects.name)
    AND NOT public.operator_evidence_is_attached(storage.objects.name)
  )
));
REVOKE ALL ON FUNCTION public.begin_operator_authority_evidence(uuid,uuid,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.attach_operator_authority_evidence(uuid,bigint) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_operator_authority_evidence(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.operator_evidence_is_attached(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.begin_operator_authority_evidence(uuid,uuid,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.attach_operator_authority_evidence(uuid,bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_operator_authority_evidence(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.operator_evidence_is_attached(text) TO authenticated;
COMMIT;
