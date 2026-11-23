-- Separate operator declarations from compliance decisions. This migration
-- adds a review surface only: it does not grant or revoke existing capabilities.
BEGIN;

CREATE TABLE public.operator_due_diligence (
  application_id uuid PRIMARY KEY REFERENCES public.operator_applications(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  relationship text CHECK (relationship IN ('owner', 'authorized_manager')),
  authority_summary text,
  beneficial_owners jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(beneficial_owners) = 'array'),
  status text NOT NULL DEFAULT 'requires_review'
    CHECK (status IN ('requires_review', 'needs_information', 'approved', 'rejected')),
  applicant_message text,
  review_method text,
  review_evidence_reference text,
  internal_notes text,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.operator_due_diligence ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.operator_due_diligence FROM PUBLIC, anon, authenticated;

-- Preserve each decision when the applicant later edits their declaration.
-- Only the protected review function inserts; admins use the bounded API below.
CREATE TABLE public.operator_due_diligence_reviews (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  application_id uuid NOT NULL REFERENCES public.operator_applications(id) ON DELETE CASCADE,
  declaration_version bigint NOT NULL,
  decision text NOT NULL CHECK (decision IN ('needs_information', 'approved', 'rejected')),
  review_method text,
  evidence_reference text,
  internal_notes text,
  applicant_message text,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX operator_due_diligence_reviews_application_idx
  ON public.operator_due_diligence_reviews(application_id, reviewed_at DESC, id DESC);
ALTER TABLE public.operator_due_diligence_reviews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.operator_due_diligence_reviews FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.get_operator_due_diligence_history(
  p_application_id uuid, p_offset integer DEFAULT 0, p_limit integer DEFAULT 20
) RETURNS SETOF public.operator_due_diligence_reviews
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can view review history';
  END IF;
  IF p_offset IS NULL OR p_limit IS NULL OR p_offset < 0 OR p_limit NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Invalid pagination';
  END IF;
  RETURN QUERY SELECT r.* FROM public.operator_due_diligence_reviews r
    WHERE r.application_id = p_application_id
    ORDER BY r.reviewed_at DESC, r.id DESC OFFSET p_offset LIMIT p_limit;
END;
$$;

-- One narrow read API prevents direct table writes and avoids disclosing a
-- reviewer's internal notes or evidence reference to the applicant.
CREATE FUNCTION public.get_operator_due_diligence(p_application_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_user uuid := auth.uid();
  v_admin boolean;
  v_record public.operator_due_diligence%ROWTYPE;
  v_application_owner uuid;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  SELECT user_id INTO v_application_owner FROM public.operator_applications WHERE id = p_application_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Application not found'; END IF;
  v_admin := COALESCE(public.is_system_admin(v_user), false);
  IF v_application_owner <> v_user AND NOT v_admin THEN RAISE EXCEPTION 'Not permitted'; END IF;
  SELECT * INTO v_record FROM public.operator_due_diligence WHERE application_id = p_application_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  RETURN jsonb_build_object(
    'application_id', v_record.application_id, 'relationship', v_record.relationship,
    'authority_summary', v_record.authority_summary, 'beneficial_owners', v_record.beneficial_owners,
    'status', v_record.status, 'applicant_message', v_record.applicant_message,
    'version', v_record.version, 'updated_at', v_record.updated_at,
    'reviewed_at', v_record.reviewed_at,
    'review_method', CASE WHEN v_admin THEN v_record.review_method ELSE NULL END,
    'review_evidence_reference', CASE WHEN v_admin THEN v_record.review_evidence_reference ELSE NULL END,
    'internal_notes', CASE WHEN v_admin THEN v_record.internal_notes ELSE NULL END,
    'reviewed_by', CASE WHEN v_admin THEN v_record.reviewed_by ELSE NULL END
  );
END;
$$;

CREATE FUNCTION public.save_operator_due_diligence(
  p_application_id uuid, p_relationship text, p_authority_summary text,
  p_beneficial_owners jsonb, p_expected_version bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_user uuid := auth.uid();
  v_owner uuid;
  v_record public.operator_due_diligence%ROWTYPE;
  v_version bigint;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF p_expected_version IS NULL OR p_expected_version < 0 THEN RAISE EXCEPTION 'Version required'; END IF;
  IF p_relationship IS NOT NULL AND p_relationship NOT IN ('owner', 'authorized_manager') THEN
    RAISE EXCEPTION 'Invalid property relationship';
  END IF;
  IF p_authority_summary IS NOT NULL AND length(p_authority_summary) > 4000 THEN
    RAISE EXCEPTION 'Authority summary is too long';
  END IF;
  IF p_beneficial_owners IS NULL OR jsonb_typeof(p_beneficial_owners) <> 'array'
     OR jsonb_array_length(p_beneficial_owners) > 32 OR pg_column_size(p_beneficial_owners) > 32768 THEN
    RAISE EXCEPTION 'Invalid beneficial owners';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_beneficial_owners) AS o(value)
      WHERE jsonb_typeof(o.value) <> 'object'
      OR EXISTS (SELECT 1 FROM jsonb_object_keys(o.value) AS k(key)
        WHERE k.key NOT IN ('name', 'entity_type', 'control_description', 'identifier'))
      OR (o.value ? 'entity_type' AND o.value->>'entity_type' NOT IN ('person', 'company'))
      OR EXISTS (SELECT 1 FROM jsonb_each(o.value) AS e(key, value)
        WHERE jsonb_typeof(e.value) NOT IN ('string', 'null') OR length(e.value #>> '{}') > 1000)) THEN
    RAISE EXCEPTION 'Invalid beneficial owner details';
  END IF;
  -- The existing application row serializes initial insert and later updates.
  SELECT user_id INTO v_owner FROM public.operator_applications WHERE id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Application not found'; END IF;
  IF v_owner <> v_user THEN RAISE EXCEPTION 'Only the applicant can save declarations'; END IF;
  SELECT * INTO v_record FROM public.operator_due_diligence WHERE application_id = p_application_id FOR UPDATE;
  v_version := CASE WHEN FOUND THEN v_record.version ELSE 0 END;
  IF v_version <> p_expected_version THEN RAISE EXCEPTION 'Declaration changed; refresh before saving'; END IF;
  -- A retry or unchanged draft must not invalidate a completed review.
  IF v_version > 0 AND v_record.relationship IS NOT DISTINCT FROM p_relationship
      AND v_record.authority_summary IS NOT DISTINCT FROM NULLIF(trim(p_authority_summary), '')
      AND v_record.beneficial_owners = p_beneficial_owners THEN
    RETURN public.get_operator_due_diligence(p_application_id);
  END IF;
  INSERT INTO public.operator_due_diligence (
    application_id, user_id, relationship, authority_summary, beneficial_owners
  ) VALUES (p_application_id, v_user, p_relationship, NULLIF(trim(p_authority_summary), ''), p_beneficial_owners)
  ON CONFLICT (application_id) DO UPDATE SET
    relationship = EXCLUDED.relationship,
    authority_summary = EXCLUDED.authority_summary,
    beneficial_owners = EXCLUDED.beneficial_owners,
    status = 'requires_review', applicant_message = NULL,
    review_method = NULL, review_evidence_reference = NULL, internal_notes = NULL,
    reviewed_by = NULL, reviewed_at = NULL,
    version = public.operator_due_diligence.version + 1, updated_at = now();
  PERFORM public.log_audit_event(
    p_event_type => 'operator_due_diligence_saved', p_entity_type => 'operator_application',
    p_entity_id => p_application_id::text,
    p_payload => jsonb_build_object('status', 'requires_review')
  );
  RETURN public.get_operator_due_diligence(p_application_id);
END;
$$;

CREATE FUNCTION public.review_operator_due_diligence(
  p_application_id uuid, p_decision text, p_method text, p_evidence_reference text,
  p_internal_notes text, p_applicant_message text, p_expected_version bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_user uuid := auth.uid();
  v_record public.operator_due_diligence%ROWTYPE;
BEGIN
  IF v_user IS NULL OR NOT COALESCE(public.is_system_admin(v_user), false) THEN
    RAISE EXCEPTION 'Only system admins can review declarations';
  END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('needs_information', 'approved', 'rejected') THEN
    RAISE EXCEPTION 'Invalid review decision';
  END IF;
  IF p_expected_version IS NULL OR p_expected_version < 1 THEN RAISE EXCEPTION 'Version required'; END IF;
  IF COALESCE(length(p_internal_notes),0) > 4000 OR COALESCE(length(p_applicant_message),0) > 2000
    OR COALESCE(length(p_method),0) > 200 OR COALESCE(length(p_evidence_reference),0) > 1000 THEN
    RAISE EXCEPTION 'Review details are too long';
  END IF;
  IF p_decision = 'approved' AND (NULLIF(trim(p_method), '') IS NULL
      OR NULLIF(trim(p_evidence_reference), '') IS NULL
      OR NULLIF(trim(p_internal_notes), '') IS NULL) THEN
    RAISE EXCEPTION 'Approval requires an independent verification method, evidence reference and notes';
  END IF;
  IF p_decision IN ('needs_information', 'rejected') AND NULLIF(trim(p_applicant_message), '') IS NULL THEN
    RAISE EXCEPTION 'A message for the applicant is required';
  END IF;
  -- Match the ordering used by the applicant's write to avoid lock inversion.
  PERFORM 1 FROM public.operator_applications WHERE id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Application not found'; END IF;
  SELECT * INTO v_record FROM public.operator_due_diligence WHERE application_id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Declaration not found'; END IF;
  IF v_record.version <> p_expected_version THEN RAISE EXCEPTION 'Declaration changed; refresh before review'; END IF;
  IF p_decision = 'approved' AND (v_record.relationship IS NULL OR NULLIF(trim(v_record.authority_summary),'') IS NULL
      OR jsonb_array_length(v_record.beneficial_owners) = 0
      OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_record.beneficial_owners) AS o(value)
        WHERE NULLIF(trim(o.value->>'name'),'') IS NULL OR NULLIF(trim(o.value->>'entity_type'),'') IS NULL
          OR NULLIF(trim(o.value->>'control_description'),'') IS NULL)) THEN
    RAISE EXCEPTION 'Complete the property authority and beneficial-owner declarations first';
  END IF;
  UPDATE public.operator_due_diligence SET
    status = p_decision,
    applicant_message = NULLIF(trim(p_applicant_message), ''),
    review_method = NULLIF(trim(p_method), ''),
    review_evidence_reference = NULLIF(trim(p_evidence_reference), ''),
    internal_notes = NULLIF(trim(p_internal_notes), ''),
    reviewed_by = v_user, reviewed_at = now(), version = version + 1, updated_at = now()
  WHERE application_id = p_application_id;
  INSERT INTO public.operator_due_diligence_reviews (
    application_id, declaration_version, decision, review_method,
    evidence_reference, internal_notes, applicant_message, reviewed_by
  ) VALUES (
    p_application_id, v_record.version, p_decision, NULLIF(trim(p_method), ''),
    NULLIF(trim(p_evidence_reference), ''), NULLIF(trim(p_internal_notes), ''),
    NULLIF(trim(p_applicant_message), ''), v_user
  );
  PERFORM public.log_audit_event(
    p_event_type => 'operator_due_diligence_reviewed', p_entity_type => 'operator_application',
    p_entity_id => p_application_id::text, p_payload => jsonb_build_object('status', p_decision)
  );
  RETURN public.get_operator_due_diligence(p_application_id);
END;
$$;

REVOKE ALL ON FUNCTION public.get_operator_due_diligence(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_operator_due_diligence_history(uuid, integer, integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.save_operator_due_diligence(uuid, text, text, jsonb, bigint) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.review_operator_due_diligence(uuid, text, text, text, text, text, bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_operator_due_diligence(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_operator_due_diligence_history(uuid, integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.save_operator_due_diligence(uuid, text, text, jsonb, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.review_operator_due_diligence(uuid, text, text, text, text, text, bigint) TO authenticated;
COMMIT;
