-- Property review is independent for every hotel. Existing hotels retain their
-- historical access; newly created hotels are private until admin approval.
BEGIN;
LOCK TABLE public.hotels IN SHARE ROW EXCLUSIVE MODE;
CREATE TABLE public.property_due_diligence (
  hotel_id uuid PRIMARY KEY REFERENCES public.hotels(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('legacy_approved','draft','submitted','approved','rejected','needs_information')),
  relationship text CHECK (relationship IN ('owner','authorized_manager')),
  authority_summary text,
  beneficial_owners jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(beneficial_owners) = 'array'),
  applicant_message text,
  review_method text,
  review_evidence_reference text,
  internal_notes text,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.property_due_diligence ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.property_due_diligence FROM PUBLIC, anon, authenticated;
-- Preserve previously approved complete properties without inventing a new
-- review. Incomplete legacy records must be completed before public use.
INSERT INTO public.property_due_diligence(hotel_id,status)
SELECT id, CASE WHEN NULLIF(trim(name),'') IS NOT NULL
  AND NULLIF(trim(address),'') IS NOT NULL AND NULLIF(trim(city),'') IS NOT NULL
  AND NULLIF(trim(region),'') IS NOT NULL AND NULLIF(trim(country),'') IS NOT NULL
  AND NULLIF(trim(phone_number),'') IS NOT NULL AND NULLIF(trim(email),'') IS NOT NULL
  AND location IS NOT NULL AND COALESCE(total_rooms,0) >= 1
  THEN 'legacy_approved' ELSE 'draft' END FROM public.hotels;
CREATE FUNCTION public.require_approved_manager_for_property() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF COALESCE(auth.role(),'') <> 'service_role' AND (auth.uid() IS NULL OR (NOT COALESCE(public.is_system_admin(auth.uid()),false)
     AND (NEW.manager_user_id IS DISTINCT FROM auth.uid()
       OR NOT COALESCE(public.user_has_role(auth.uid(),'hotel_admin'),false)))) THEN
    RAISE EXCEPTION 'Approved manager access is required to add a property';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.require_approved_manager_for_property() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER require_approved_manager_for_property BEFORE INSERT ON public.hotels
  FOR EACH ROW EXECUTE FUNCTION public.require_approved_manager_for_property();
CREATE FUNCTION public.init_property_due_diligence() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN INSERT INTO public.property_due_diligence(hotel_id) VALUES (NEW.id); RETURN NEW; END; $$;
REVOKE ALL ON FUNCTION public.init_property_due_diligence() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER init_property_due_diligence AFTER INSERT ON public.hotels
  FOR EACH ROW EXECUTE FUNCTION public.init_property_due_diligence();
-- A materially different property must be reviewed again, including an
-- existing property previously granted legacy access. Routine no-op saves and
-- fields unrelated to ownership/location do not affect its publication.
CREATE FUNCTION public.invalidate_property_on_material_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF OLD.manager_user_id IS DISTINCT FROM NEW.manager_user_id
      OR OLD.name IS DISTINCT FROM NEW.name OR OLD.address IS DISTINCT FROM NEW.address
      OR OLD.city IS DISTINCT FROM NEW.city OR OLD.region IS DISTINCT FROM NEW.region
      OR OLD.country IS DISTINCT FROM NEW.country
      OR OLD.location::text IS DISTINCT FROM NEW.location::text THEN
    UPDATE public.property_due_diligence SET status='draft',applicant_message=NULL,
      review_method=NULL,review_evidence_reference=NULL,internal_notes=NULL,
      reviewed_by=NULL,reviewed_at=NULL,version=version+1,updated_at=now()
      WHERE hotel_id=NEW.id AND status IN ('legacy_approved','approved','submitted');
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.invalidate_property_on_material_change() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER invalidate_property_on_material_change AFTER UPDATE ON public.hotels
  FOR EACH ROW EXECUTE FUNCTION public.invalidate_property_on_material_change();

CREATE FUNCTION public.hotel_is_public(p_hotel_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT EXISTS (SELECT 1 FROM public.property_due_diligence d JOIN public.hotels h ON h.id=d.hotel_id
    WHERE d.hotel_id=p_hotel_id
      AND (d.status='legacy_approved' OR (d.status='approved' AND EXISTS
        (SELECT 1 FROM public.kyc_profiles k WHERE k.user_id=h.manager_user_id AND k.status='approved')))
      AND COALESCE(h.is_active,false)
      AND NULLIF(trim(h.name),'') IS NOT NULL AND NULLIF(trim(h.address),'') IS NOT NULL
      AND NULLIF(trim(h.city),'') IS NOT NULL AND NULLIF(trim(h.region),'') IS NOT NULL
      AND NULLIF(trim(h.country),'') IS NOT NULL AND NULLIF(trim(h.phone_number),'') IS NOT NULL
      AND NULLIF(trim(h.email),'') IS NOT NULL AND h.location IS NOT NULL AND COALESCE(h.total_rooms,0)>=1
      AND EXISTS (SELECT 1 FROM public.hotel_rooms r JOIN public.offerings o ON o.id=r.offering_id AND o.hotel_id=h.id
        WHERE r.hotel_id=h.id AND COALESCE(r.is_active,false) AND COALESCE(o.is_available,false) AND o.price > 0));
$$;
REVOKE ALL ON FUNCTION public.hotel_is_public(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.hotel_is_public(uuid) TO anon, authenticated, service_role;
CREATE FUNCTION public.list_public_hotels(p_query text DEFAULT '', p_limit integer DEFAULT 200)
RETURNS SETOF public.hotels LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
  SELECT h.* FROM public.hotels h WHERE public.hotel_is_public(h.id)
    AND (COALESCE(trim(p_query),'')='' OR strpos(lower(COALESCE(h.name,'')),lower(trim(p_query)))>0
      OR strpos(lower(COALESCE(h.description,'')),lower(trim(p_query)))>0)
  ORDER BY h.name ASC,h.id LIMIT LEAST(GREATEST(COALESCE(p_limit,200),1),300);
$$;
CREATE FUNCTION public.get_public_hotel(p_hotel_id uuid)
RETURNS SETOF public.hotels LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
  SELECT h.* FROM public.hotels h WHERE h.id=p_hotel_id AND public.hotel_is_public(h.id);
$$;
REVOKE ALL ON FUNCTION public.list_public_hotels(text,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_public_hotel(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_public_hotels(text,integer), public.get_public_hotel(uuid) TO anon,authenticated,service_role;
DROP POLICY IF EXISTS hotels_select_public_or_owner ON public.hotels;
CREATE POLICY hotels_select_public_or_owner ON public.hotels FOR SELECT
USING (public.hotel_is_public(id));
-- The existing hotels_manage_own policy allows managers/admins to read drafts.

CREATE FUNCTION public.can_view_property_due_diligence(p_hotel_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT auth.uid() IS NOT NULL AND (COALESCE(public.is_system_admin(auth.uid()),false)
    OR EXISTS (SELECT 1 FROM public.hotels h WHERE h.id=p_hotel_id AND h.manager_user_id=auth.uid() AND public.user_has_role(auth.uid(),'hotel_admin')));
$$;
REVOKE ALL ON FUNCTION public.can_view_property_due_diligence(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_view_property_due_diligence(uuid) TO authenticated;
CREATE FUNCTION public.get_property_due_diligence(p_hotel_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE r public.property_due_diligence%ROWTYPE; v_admin boolean;
BEGIN
  IF NOT COALESCE(public.can_view_property_due_diligence(p_hotel_id),false) THEN RAISE EXCEPTION 'Not permitted'; END IF;
  SELECT * INTO r FROM public.property_due_diligence WHERE hotel_id=p_hotel_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Property not found'; END IF;
  v_admin := COALESCE(public.is_system_admin(auth.uid()),false);
  RETURN jsonb_build_object('hotel_id',r.hotel_id,'status',r.status,'relationship',r.relationship,
    'authority_summary',r.authority_summary,'beneficial_owners',r.beneficial_owners,
    'version',r.version,'updated_at',r.updated_at,'applicant_message',r.applicant_message,
    'review_method',CASE WHEN v_admin THEN r.review_method END,
    'review_evidence_reference',CASE WHEN v_admin THEN r.review_evidence_reference END,
    'internal_notes',CASE WHEN v_admin THEN r.internal_notes END,
    'reviewed_by',CASE WHEN v_admin THEN r.reviewed_by END);
END; $$;

CREATE FUNCTION public.save_property_due_diligence(p_hotel_id uuid,p_relationship text,p_authority_summary text,
  p_beneficial_owners jsonb,p_expected_version bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE r public.property_due_diligence%ROWTYPE;
BEGIN
  IF NOT COALESCE(public.can_view_property_due_diligence(p_hotel_id),false) THEN RAISE EXCEPTION 'Not permitted'; END IF;
  IF p_relationship IS NOT NULL AND p_relationship NOT IN ('owner','authorized_manager') THEN RAISE EXCEPTION 'Invalid relationship'; END IF;
  IF COALESCE(length(p_authority_summary),0)>4000 OR p_beneficial_owners IS NULL OR jsonb_typeof(p_beneficial_owners)<>'array' THEN RAISE EXCEPTION 'Invalid declaration'; END IF;
  IF jsonb_array_length(p_beneficial_owners)>32 OR pg_column_size(p_beneficial_owners)>32768 THEN RAISE EXCEPTION 'Invalid declaration'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_beneficial_owners) o(value)
    WHERE jsonb_typeof(o.value)<>'object' OR EXISTS (SELECT 1 FROM jsonb_object_keys(o.value) k(key) WHERE k.key NOT IN ('name','entity_type','control_description','identifier'))
      OR (o.value ? 'entity_type' AND o.value->>'entity_type' NOT IN ('person','company'))
      OR EXISTS (SELECT 1 FROM jsonb_each(o.value) e(key,value) WHERE jsonb_typeof(e.value) NOT IN ('string','null') OR length(e.value #>> '{}')>1000)) THEN RAISE EXCEPTION 'Invalid beneficial owner details'; END IF;
  PERFORM 1 FROM public.hotels WHERE id=p_hotel_id FOR UPDATE;
  SELECT * INTO r FROM public.property_due_diligence WHERE hotel_id=p_hotel_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Property not found'; END IF;
  IF p_expected_version IS NULL OR p_expected_version<>r.version THEN RAISE EXCEPTION 'Declaration changed; refresh before saving'; END IF;
  IF r.relationship IS NOT DISTINCT FROM p_relationship AND r.authority_summary IS NOT DISTINCT FROM NULLIF(trim(p_authority_summary),'') AND r.beneficial_owners=p_beneficial_owners THEN RETURN public.get_property_due_diligence(p_hotel_id); END IF;
  UPDATE public.property_due_diligence SET relationship=p_relationship,authority_summary=NULLIF(trim(p_authority_summary),''),beneficial_owners=p_beneficial_owners,
    status='draft',applicant_message=NULL,
    review_method=NULL,review_evidence_reference=NULL,internal_notes=NULL,reviewed_by=NULL,reviewed_at=NULL,version=version+1,updated_at=now()
    WHERE hotel_id=p_hotel_id;
  PERFORM public.log_audit_event(p_event_type=>'property_declaration_saved',p_entity_type=>'hotel',p_entity_id=>p_hotel_id::text);
  RETURN public.get_property_due_diligence(p_hotel_id);
END; $$;

CREATE TABLE public.property_authority_evidence (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), hotel_id uuid NOT NULL REFERENCES public.hotels(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,request_id uuid NOT NULL,
  evidence_type text NOT NULL CHECK (evidence_type IN ('authority','registration','owner')),
  content_type text NOT NULL CHECK (content_type IN ('image/jpeg','image/png','image/webp','application/pdf')),
  object_path text NOT NULL UNIQUE,state text NOT NULL DEFAULT 'pending_upload' CHECK (state IN ('pending_upload','attached')),
  created_at timestamptz NOT NULL DEFAULT now(),attached_at timestamptz, UNIQUE (user_id, request_id)
);
ALTER TABLE public.property_authority_evidence ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.property_authority_evidence FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.begin_property_authority_evidence(p_hotel_id uuid,p_request_id uuid,p_evidence_type text,p_content_type text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE r public.property_authority_evidence%ROWTYPE; v_user uuid:=auth.uid(); v_id uuid;
BEGIN
  IF NOT COALESCE(public.can_view_property_due_diligence(p_hotel_id),false) THEN RAISE EXCEPTION 'Not permitted'; END IF;
  IF p_request_id IS NULL OR p_evidence_type IS NULL OR p_evidence_type NOT IN ('authority','registration','owner') OR p_content_type IS NULL OR p_content_type NOT IN ('image/jpeg','image/png','image/webp','application/pdf') THEN RAISE EXCEPTION 'Invalid evidence'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_user::text||':'||p_request_id::text,0));
  SELECT * INTO r FROM public.property_authority_evidence WHERE user_id=v_user AND request_id=p_request_id;
  IF FOUND THEN
    IF r.hotel_id<>p_hotel_id OR r.evidence_type<>p_evidence_type OR r.content_type<>p_content_type THEN RAISE EXCEPTION 'Request already used for different evidence'; END IF;
  ELSE
    v_id:=gen_random_uuid();
    INSERT INTO public.property_authority_evidence(id,hotel_id,user_id,request_id,evidence_type,content_type,object_path)
      VALUES(v_id,p_hotel_id,v_user,p_request_id,p_evidence_type,p_content_type,v_user::text||'/property-authority/'||v_id::text)
      RETURNING * INTO r;
  END IF;
  RETURN jsonb_build_object('id',r.id,'object_path',r.object_path,'state',r.state);
END; $$;

CREATE FUNCTION public.attach_property_authority_evidence(p_evidence_id uuid,p_expected_version bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE e public.property_authority_evidence%ROWTYPE; r public.property_due_diligence%ROWTYPE; v_metadata jsonb; v_size bigint;
BEGIN
  SELECT * INTO e FROM public.property_authority_evidence WHERE id=p_evidence_id AND user_id=auth.uid();
  IF NOT FOUND OR NOT COALESCE(public.can_view_property_due_diligence(e.hotel_id),false) THEN RAISE EXCEPTION 'Evidence not found'; END IF;
  PERFORM 1 FROM public.hotels WHERE id=e.hotel_id FOR UPDATE;
  SELECT * INTO r FROM public.property_due_diligence WHERE hotel_id=e.hotel_id FOR UPDATE;
  SELECT * INTO e FROM public.property_authority_evidence WHERE id=p_evidence_id FOR UPDATE;
  IF e.state='attached' THEN RETURN jsonb_build_object('state','attached','version',r.version); END IF;
  IF p_expected_version IS NULL OR p_expected_version<>r.version THEN RAISE EXCEPTION 'Declaration changed; refresh before attaching evidence'; END IF;
  SELECT metadata INTO v_metadata FROM storage.objects WHERE bucket_id='kyc-documents' AND name=e.object_path FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Evidence upload not found'; END IF;
  IF COALESCE(v_metadata->>'size','') !~ '^[0-9]+$' THEN RAISE EXCEPTION 'Evidence size unavailable'; END IF;
  v_size:=(v_metadata->>'size')::bigint;
  IF v_size < 1 OR v_size > 10485760 OR COALESCE(v_metadata->>'mimetype','')<>e.content_type THEN RAISE EXCEPTION 'Evidence type or size invalid'; END IF;
  UPDATE public.property_authority_evidence SET state='attached',attached_at=now() WHERE id=e.id;
  UPDATE public.property_due_diligence SET status='draft',applicant_message=NULL,
    review_method=NULL,review_evidence_reference=NULL,internal_notes=NULL,reviewed_by=NULL,reviewed_at=NULL,version=version+1,updated_at=now()
    WHERE hotel_id=e.hotel_id RETURNING * INTO r;
  PERFORM public.log_audit_event(p_event_type=>'property_authority_evidence_attached',p_entity_type=>'hotel',p_entity_id=>e.hotel_id::text,p_payload=>jsonb_build_object('evidence_type',e.evidence_type));
  RETURN jsonb_build_object('state','attached','version',r.version);
END; $$;
CREATE FUNCTION public.get_property_authority_evidence(p_hotel_id uuid)
RETURNS TABLE(id uuid,evidence_type text,object_path text,attached_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF NOT COALESCE(public.can_view_property_due_diligence(p_hotel_id),false) THEN RAISE EXCEPTION 'Not permitted'; END IF;
  RETURN QUERY SELECT e.id,e.evidence_type,e.object_path,e.attached_at FROM public.property_authority_evidence e WHERE e.hotel_id=p_hotel_id AND e.state='attached' ORDER BY e.attached_at DESC,e.id;
END; $$;
CREATE FUNCTION public.property_evidence_is_attached(p_path text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM public.property_authority_evidence e WHERE e.object_path=p_path AND e.state='attached' AND (e.user_id=auth.uid() OR COALESCE(public.is_system_admin(auth.uid()),false)));
$$;
DROP POLICY IF EXISTS kyc_documents_storage_delete_own_or_admin ON storage.objects;
CREATE POLICY kyc_documents_storage_delete_own_or_admin ON storage.objects FOR DELETE TO authenticated
USING (bucket_id='kyc-documents' AND (public.is_system_admin(auth.uid()) OR ((storage.foldername(name))[1]=auth.uid()::text
  AND NOT EXISTS (SELECT 1 FROM public.kyc_documents kd WHERE kd.document_url=storage.objects.name)
  AND NOT public.operator_evidence_is_attached(storage.objects.name)
  AND NOT public.property_evidence_is_attached(storage.objects.name))));

CREATE FUNCTION public.submit_property_due_diligence(p_hotel_id uuid,p_expected_version bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE r public.property_due_diligence%ROWTYPE;
BEGIN
  IF NOT COALESCE(public.can_view_property_due_diligence(p_hotel_id),false) THEN RAISE EXCEPTION 'Not permitted'; END IF;
  PERFORM 1 FROM public.hotels WHERE id=p_hotel_id FOR UPDATE;
  SELECT * INTO r FROM public.property_due_diligence WHERE hotel_id=p_hotel_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Property not found'; END IF;
  IF p_expected_version IS NULL OR r.version<>p_expected_version THEN RAISE EXCEPTION 'Declaration changed; refresh before submitting'; END IF;
  IF r.status='legacy_approved' THEN RAISE EXCEPTION 'Existing property is already available'; END IF;
  IF r.relationship IS NULL OR NULLIF(trim(r.authority_summary),'') IS NULL OR jsonb_array_length(r.beneficial_owners)=0 OR EXISTS
    (SELECT 1 FROM jsonb_array_elements(r.beneficial_owners) o(value) WHERE NULLIF(trim(o.value->>'name'),'') IS NULL OR NULLIF(trim(o.value->>'entity_type'),'') IS NULL OR NULLIF(trim(o.value->>'control_description'),'') IS NULL)
    OR NOT EXISTS (SELECT 1 FROM public.property_authority_evidence WHERE hotel_id=p_hotel_id AND state='attached' AND evidence_type='authority') THEN RAISE EXCEPTION 'Complete authority, owners and attach evidence before submitting'; END IF;
  UPDATE public.property_due_diligence SET status='submitted',applicant_message=NULL,version=version+1,updated_at=now() WHERE hotel_id=p_hotel_id;
  PERFORM public.log_audit_event(p_event_type=>'property_review_submitted',p_entity_type=>'hotel',p_entity_id=>p_hotel_id::text);
  RETURN public.get_property_due_diligence(p_hotel_id);
END; $$;

CREATE TABLE public.property_due_diligence_reviews (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,hotel_id uuid NOT NULL REFERENCES public.hotels(id) ON DELETE CASCADE,
  declaration_version bigint NOT NULL,decision text NOT NULL,review_method text,evidence_reference text,
  internal_notes text,applicant_message text,reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,reviewed_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.property_due_diligence_reviews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.property_due_diligence_reviews FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.review_property_due_diligence(p_hotel_id uuid,p_decision text,p_method text,p_evidence_reference text,
  p_internal_notes text,p_applicant_message text,p_expected_version bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE r public.property_due_diligence%ROWTYPE; h public.hotels%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()),false) THEN RAISE EXCEPTION 'Only system admins can review properties'; END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('approved','rejected','needs_information') THEN RAISE EXCEPTION 'Invalid decision'; END IF;
  IF COALESCE(length(p_method),0)>200 OR COALESCE(length(p_evidence_reference),0)>1000 OR COALESCE(length(p_internal_notes),0)>4000 OR COALESCE(length(p_applicant_message),0)>2000 THEN RAISE EXCEPTION 'Review details are too long'; END IF;
  IF p_decision='approved' AND (NULLIF(trim(p_method),'') IS NULL OR NULLIF(trim(p_evidence_reference),'') IS NULL OR NULLIF(trim(p_internal_notes),'') IS NULL) THEN RAISE EXCEPTION 'Approval requires independent verification method, evidence reference and notes'; END IF;
  IF p_decision IN ('rejected','needs_information') AND NULLIF(trim(p_applicant_message),'') IS NULL THEN RAISE EXCEPTION 'A message for the applicant is required'; END IF;
  SELECT * INTO h FROM public.hotels WHERE id=p_hotel_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Property not found'; END IF;
  SELECT * INTO r FROM public.property_due_diligence WHERE hotel_id=p_hotel_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Property declaration not found'; END IF;
  IF p_expected_version IS NULL OR r.version<>p_expected_version THEN RAISE EXCEPTION 'Declaration changed; refresh before review'; END IF;
  IF r.status <> 'submitted' THEN RAISE EXCEPTION 'Property must be submitted before review'; END IF;
  IF p_decision='approved' AND (NULLIF(trim(h.name),'') IS NULL OR NULLIF(trim(h.address),'') IS NULL
    OR NULLIF(trim(h.city),'') IS NULL OR NULLIF(trim(h.region),'') IS NULL OR NULLIF(trim(h.country),'') IS NULL
    OR NULLIF(trim(h.phone_number),'') IS NULL OR NULLIF(trim(h.email),'') IS NULL OR h.location IS NULL OR COALESCE(h.total_rooms,0)<1
    OR r.relationship IS NULL OR NULLIF(trim(r.authority_summary),'') IS NULL OR jsonb_array_length(r.beneficial_owners)=0
    OR EXISTS (SELECT 1 FROM jsonb_array_elements(r.beneficial_owners) o(value) WHERE NULLIF(trim(o.value->>'name'),'') IS NULL OR NULLIF(trim(o.value->>'entity_type'),'') IS NULL OR NULLIF(trim(o.value->>'control_description'),'') IS NULL)
    OR NOT EXISTS (SELECT 1 FROM public.property_authority_evidence e WHERE e.hotel_id=p_hotel_id AND e.state='attached' AND e.evidence_type='authority')
    OR NOT EXISTS (SELECT 1 FROM public.kyc_profiles k WHERE k.user_id=h.manager_user_id AND k.status='approved')) THEN
      RAISE EXCEPTION 'Property, manager verification, authority and owner evidence must be complete';
  END IF;
  UPDATE public.property_due_diligence SET status=p_decision,applicant_message=NULLIF(trim(p_applicant_message),''),
    review_method=NULLIF(trim(p_method),''),review_evidence_reference=NULLIF(trim(p_evidence_reference),''),internal_notes=NULLIF(trim(p_internal_notes),''),
    reviewed_by=auth.uid(),reviewed_at=now(),version=version+1,updated_at=now() WHERE hotel_id=p_hotel_id;
  INSERT INTO public.property_due_diligence_reviews(hotel_id,declaration_version,decision,review_method,evidence_reference,internal_notes,applicant_message,reviewed_by)
    VALUES (p_hotel_id,r.version,p_decision,NULLIF(trim(p_method),''),NULLIF(trim(p_evidence_reference),''),NULLIF(trim(p_internal_notes),''),NULLIF(trim(p_applicant_message),''),auth.uid());
  PERFORM public.log_audit_event(p_event_type=>'property_reviewed',p_entity_type=>'hotel',p_entity_id=>p_hotel_id::text,p_payload=>jsonb_build_object('status',p_decision));
  RETURN public.get_property_due_diligence(p_hotel_id);
END; $$;
CREATE FUNCTION public.list_property_due_diligence(p_offset integer DEFAULT 0,p_limit integer DEFAULT 25)
RETURNS TABLE(hotel_id uuid,hotel_name text,manager_user_id uuid,status text,version bigint,updated_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()),false) THEN RAISE EXCEPTION 'Only system admins can view properties'; END IF;
  IF p_offset IS NULL OR p_offset<0 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;
  RETURN QUERY SELECT h.id,h.name::text,h.manager_user_id,d.status,d.version,d.updated_at FROM public.hotels h JOIN public.property_due_diligence d ON d.hotel_id=h.id ORDER BY d.updated_at DESC,h.id OFFSET p_offset LIMIT p_limit;
END; $$;

REVOKE ALL ON FUNCTION public.get_property_due_diligence(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.save_property_due_diligence(uuid,text,text,jsonb,bigint) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.submit_property_due_diligence(uuid,bigint) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.review_property_due_diligence(uuid,text,text,text,text,text,bigint) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.list_property_due_diligence(integer,integer) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.begin_property_authority_evidence(uuid,uuid,text,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.attach_property_authority_evidence(uuid,bigint) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.get_property_authority_evidence(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.property_evidence_is_attached(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_property_due_diligence(uuid),public.save_property_due_diligence(uuid,text,text,jsonb,bigint),
  public.submit_property_due_diligence(uuid,bigint),public.review_property_due_diligence(uuid,text,text,text,text,text,bigint),
  public.list_property_due_diligence(integer,integer),public.begin_property_authority_evidence(uuid,uuid,text,text),
  public.attach_property_authority_evidence(uuid,bigint),public.get_property_authority_evidence(uuid),public.property_evidence_is_attached(text) TO authenticated;

-- Public map endpoint must not expose drafts even for an authenticated manager.
CREATE OR REPLACE FUNCTION public.get_hotels_in_bounding_box(north double precision,south double precision,east double precision,west double precision)
RETURNS SETOF public.hotels LANGUAGE sql STABLE SET search_path=public,extensions,pg_temp AS $$
 SELECT h.* FROM public.hotels h WHERE public.hotel_is_public(h.id)
   AND ST_Contains(ST_MakeEnvelope(west,south,east,north,4326),h.location::geometry);
$$;

-- Availability is a customer surface even when the caller also manages the
-- hotel; do not expose draft rooms through a guessed hotel identifier.
CREATE OR REPLACE FUNCTION public.get_available_rooms(p_hotel_id uuid,p_offering_id uuid,p_start date,p_end date)
RETURNS SETOF public.hotel_rooms LANGUAGE sql STABLE SET search_path=public,pg_temp AS $$
  SELECT r.* FROM public.hotel_rooms r JOIN public.offerings o ON o.id=r.offering_id AND o.hotel_id=r.hotel_id
  WHERE public.hotel_is_public(p_hotel_id) AND r.hotel_id=p_hotel_id AND r.offering_id=p_offering_id
    AND COALESCE(r.is_active,false) AND COALESCE(o.is_available,false) AND o.price>0
    AND p_start IS NOT NULL AND p_end IS NOT NULL AND p_end>=p_start
    AND NOT EXISTS (SELECT 1 FROM public.room_statuses s JOIN generate_series(p_start,p_end,interval '1 day') g(day)
      ON s.date=g.day::date WHERE s.room_id=r.id AND s.status IN ('booked','pending','not_available'))
  ORDER BY r.room_number;
$$;

CREATE OR REPLACE FUNCTION public.search_hotels_advanced(
  search_query text DEFAULT ''::text,
  region_filter text DEFAULT ''::text,
  city_filter text DEFAULT ''::text,
  min_price numeric DEFAULT NULL::numeric,
  max_price numeric DEFAULT NULL::numeric,
  guests integer DEFAULT NULL::integer,
  start_date date DEFAULT NULL::date,
  end_date date DEFAULT NULL::date,
  sort_option text DEFAULT 'relevance'::text,
  limit_count integer DEFAULT 20,
  offset_count integer DEFAULT 0
)
RETURNS TABLE(
  hotel_id uuid,
  hotel_name text,
  hotel_address text,
  city text,
  region text,
  country text,
  rating numeric,
  images character varying,
  available_rooms integer,
  cheapest_price numeric,
  relevance numeric
)
LANGUAGE sql
AS $$
WITH matched_hotels AS (
    SELECT
        h.*,
        (
            0.8 * ts_rank(h.search_vector, plainto_tsquery('simple', search_query)) +
            0.1 * CASE WHEN h.name ILIKE '%' || search_query || '%' THEN 1 ELSE 0 END +
            0.1 * CASE WHEN h.address ILIKE '%' || search_query || '%' THEN 1 ELSE 0 END
        ) AS relevance
    FROM public.hotels h
    WHERE public.hotel_is_public(h.id) AND
        (
            search_query IS NULL OR search_query = '' OR
            h.search_vector @@ plainto_tsquery('simple', search_query) OR
            h.name ILIKE '%' || search_query || '%' OR
            h.address ILIKE '%' || search_query || '%'
        )
        AND (
            region_filter = '' OR region_filter IS NULL OR
            h.region ILIKE '%' || region_filter || '%'
        )
        AND (
            city_filter = '' OR city_filter IS NULL OR
            h.city ILIKE '%' || city_filter || '%'
        )
        AND (
            start_date IS NULL OR end_date IS NULL OR end_date >= start_date
        )
),

matched_offerings AS (
    SELECT o.*
    FROM public.offerings o
    WHERE (min_price IS NULL OR o.price >= min_price)
      AND (max_price IS NULL OR o.price <= max_price)
      AND (guests IS NULL OR o.max_guests >= guests)
),

available_rooms AS (
    SELECT
        hr.hotel_id,
        COUNT(*) AS available_count
    FROM public.hotel_rooms hr
    LEFT JOIN public.room_statuses rs
        ON rs.room_id = hr.id
        AND rs.status IN ('booked', 'pending', 'not_available')
        AND (start_date IS NOT NULL OR end_date IS NOT NULL)
        AND rs.date BETWEEN COALESCE(start_date, rs.date)
                        AND COALESCE(end_date, rs.date)
    WHERE rs.id IS NULL
    GROUP BY hr.hotel_id
),

cheapest_prices AS (
    SELECT
        o.hotel_id,
        MIN(o.price) AS cheapest_price
    FROM matched_offerings o
    GROUP BY o.hotel_id
),

base_result AS (
    SELECT
        mh.id AS hotel_id,
        mh.name AS hotel_name,
        mh.address AS hotel_address,
        mh.city AS city,
        mh.region AS region,
        mh.country AS country,
        mh.rating::numeric AS rating,
        mh.images AS images,
        COALESCE(ar.available_count, 0)::integer AS available_rooms,
        cp.cheapest_price AS cheapest_price,
        mh.relevance::numeric AS relevance
    FROM matched_hotels mh
    LEFT JOIN cheapest_prices cp ON cp.hotel_id = mh.id
    LEFT JOIN available_rooms ar ON ar.hotel_id = mh.id
    WHERE cp.cheapest_price IS NOT NULL
)

SELECT *
FROM base_result
ORDER BY
    CASE WHEN sort_option = 'price_asc' THEN cheapest_price END ASC,
    CASE WHEN sort_option = 'price_desc' THEN cheapest_price END DESC,
    CASE WHEN sort_option = 'rating_asc' THEN rating END ASC,
    CASE WHEN sort_option = 'rating_desc' THEN rating END DESC,
    CASE WHEN sort_option = 'rooms_asc' THEN available_rooms END ASC,
    CASE WHEN sort_option = 'rooms_desc' THEN available_rooms END DESC,
    CASE WHEN sort_option = 'name_asc' THEN hotel_name END ASC,
    CASE WHEN sort_option = 'name_desc' THEN hotel_name END DESC,
    CASE WHEN sort_option = 'relevance' THEN relevance END DESC,
    hotel_id ASC
LIMIT limit_count
OFFSET offset_count;
$$;


-- Retire an unused legacy security-definer booking endpoint that bypasses all
-- current booking checks and accepts client-provided totals.
REVOKE ALL ON FUNCTION public.bookings_initiate(jsonb,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bookings_initiate(jsonb,jsonb,numeric) FROM PUBLIC, anon, authenticated;

-- Preserve the existing booking implementation and wire format, but validate
-- each cart entry against the same public property and its rooms/offerings
-- before any existing booking is abandoned or new reservation is written.
ALTER FUNCTION public.create_booking(jsonb,jsonb,uuid) RENAME TO create_booking_unchecked_property;
REVOKE ALL ON FUNCTION public.create_booking_unchecked_property(jsonb,jsonb,uuid) FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.create_booking(cart jsonb,user_data jsonb,p_session_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,extensions,pg_temp AS $$
DECLARE v_cart_item jsonb; v_item jsonb; v_hotel uuid; v_room uuid; v_offering uuid; v_status text;
BEGIN
  IF cart IS NULL OR jsonb_typeof(cart)<>'array' THEN RETURN jsonb_build_object('success',false,'message','A valid cart is required.'); END IF;
  IF jsonb_array_length(cart)=0 THEN RETURN jsonb_build_object('success',false,'message','A valid cart is required.'); END IF;
  FOR v_cart_item IN SELECT * FROM jsonb_array_elements(cart) LOOP
    BEGIN v_hotel:=(v_cart_item->>'hotel_id')::uuid;
    EXCEPTION WHEN invalid_text_representation THEN RETURN jsonb_build_object('success',false,'message','Invalid hotel.'); END;
    IF v_hotel IS NULL THEN RETURN jsonb_build_object('success',false,'message','Invalid hotel.'); END IF;
    -- Review decisions acquire the same locks in the same order.
    PERFORM 1 FROM public.hotels WHERE id=v_hotel AND COALESCE(is_active,false) FOR SHARE;
    IF NOT FOUND THEN RETURN jsonb_build_object('success',false,'message','Hotel is not available.'); END IF;
    SELECT status INTO v_status FROM public.property_due_diligence WHERE hotel_id=v_hotel FOR SHARE;
    IF NOT FOUND OR v_status NOT IN ('legacy_approved','approved') THEN RETURN jsonb_build_object('success',false,'message','Hotel is not available.'); END IF;
    IF NOT public.hotel_is_public(v_hotel) THEN RETURN jsonb_build_object('success',false,'message','Hotel is not available.'); END IF;
    IF jsonb_typeof(v_cart_item->'items') IS DISTINCT FROM 'array' OR jsonb_array_length(v_cart_item->'items')=0 THEN RETURN jsonb_build_object('success',false,'message','At least one valid room is required.'); END IF;
    FOR v_item IN SELECT * FROM jsonb_array_elements(v_cart_item->'items') LOOP
      BEGIN v_room:=(v_item->>'room_id')::uuid; v_offering:=(v_item->>'offering_id')::uuid;
      EXCEPTION WHEN invalid_text_representation THEN RETURN jsonb_build_object('success',false,'message','Invalid room or offering.'); END;
      IF v_room IS NULL OR v_offering IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.hotel_rooms hr JOIN public.offerings o ON o.id=hr.offering_id
        WHERE hr.id=v_room AND hr.hotel_id=v_hotel AND hr.offering_id=v_offering AND o.hotel_id=v_hotel
          AND COALESCE(hr.is_active,false) AND COALESCE(o.is_available,false) AND o.price > 0
      ) THEN RETURN jsonb_build_object('success',false,'message','Room and offering do not belong to this hotel.'); END IF;
    END LOOP;
  END LOOP;
  RETURN public.create_booking_unchecked_property(cart,user_data,p_session_id);
END; $$;
REVOKE ALL ON FUNCTION public.create_booking(jsonb,jsonb,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_booking(jsonb,jsonb,uuid) TO anon, authenticated, service_role;
COMMIT;
