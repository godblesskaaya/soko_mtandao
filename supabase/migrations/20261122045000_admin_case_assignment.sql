-- Admin case ownership with serialized, audited changes. An assignment is
-- coordination metadata and does not alter the underlying financial case.
BEGIN;
CREATE TABLE public.admin_case_assignments (
  case_type text NOT NULL CHECK (case_type IN ('dispute', 'refund')),
  case_id uuid NOT NULL,
  assigned_to uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (case_type, case_id)
);
ALTER TABLE public.admin_case_assignments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.admin_case_assignments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.admin_case_assignments TO authenticated;
CREATE POLICY admin_case_assignments_admin_select ON public.admin_case_assignments
  FOR SELECT TO authenticated USING (public.is_system_admin(auth.uid()));

CREATE OR REPLACE FUNCTION public.set_admin_case_assignment(
  p_case_type text, p_case_id uuid, p_assign_to_self boolean, p_expected_version bigint
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_previous uuid;
  v_new uuid;
  v_version bigint;
BEGIN
  IF v_actor IS NULL OR NOT COALESCE(public.is_system_admin(v_actor), false) THEN
    RAISE EXCEPTION 'Only system admins can assign cases';
  END IF;
  IF p_case_type IS NULL OR p_case_type NOT IN ('dispute', 'refund') OR
     p_case_id IS NULL OR p_assign_to_self IS NULL OR p_expected_version IS NULL OR p_expected_version < 0 THEN
    RAISE EXCEPTION 'Invalid assignment request';
  END IF;
  IF p_case_type = 'dispute' THEN
    IF NOT EXISTS (SELECT 1 FROM public.disputes WHERE id = p_case_id) THEN
      RAISE EXCEPTION 'Dispute not found';
    END IF;
  ELSE
    IF NOT EXISTS (SELECT 1 FROM public.refunds WHERE id = p_case_id) THEN
      RAISE EXCEPTION 'Refund not found';
    END IF;
  END IF;
  -- Serialize the first assignment as well as subsequent assignments.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_case_type || ':' || p_case_id::text, 0));
  SELECT a.assigned_to, a.version INTO v_previous, v_version
    FROM public.admin_case_assignments a
    WHERE a.case_type = p_case_type AND a.case_id = p_case_id FOR UPDATE;
  v_version := COALESCE(v_version, 0);
  IF v_version <> p_expected_version THEN
    RAISE EXCEPTION 'Assignment changed; refresh before trying again';
  END IF;
  v_new := CASE WHEN p_assign_to_self THEN v_actor ELSE NULL END;
  IF v_previous IS NOT DISTINCT FROM v_new THEN
    RAISE EXCEPTION 'Assignment is already up to date';
  END IF;
  INSERT INTO public.admin_case_assignments(case_type, case_id, assigned_to, updated_by, version)
  VALUES (p_case_type, p_case_id, v_new, v_actor, 1)
  ON CONFLICT (case_type, case_id) DO UPDATE SET
    assigned_to = EXCLUDED.assigned_to, updated_by = EXCLUDED.updated_by,
    version = public.admin_case_assignments.version + 1, updated_at = now();
  INSERT INTO public.admin_case_activity(case_type, case_id, event_type, actor_user_id, note)
  VALUES (p_case_type, p_case_id, 'note', v_actor,
    CASE WHEN v_new IS NULL THEN 'Case unassigned (previous owner ' || v_previous::text || ')'
      WHEN v_previous IS NULL THEN 'Case assigned to ' || v_new::text
      ELSE 'Case reassigned from ' || v_previous::text || ' to ' || v_new::text END);
END;
$$;
REVOKE ALL ON FUNCTION public.set_admin_case_assignment(text, uuid, boolean, bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_admin_case_assignment(text, uuid, boolean, bigint) TO authenticated;
COMMIT;
