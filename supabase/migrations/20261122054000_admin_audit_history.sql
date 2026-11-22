-- Return a bounded, minimal audit history to authorized admins. Historical
-- event origin cannot be established because the old audit RPC accepted client
-- calls, so this function deliberately makes no provenance assertions.
BEGIN;
CREATE OR REPLACE FUNCTION public.admin_audit_history(
  p_search text DEFAULT '', p_offset integer DEFAULT 0, p_limit integer DEFAULT 26
) RETURNS TABLE (
  id bigint, actor_user_id uuid, event_type text, entity_type text,
  entity_id text, reason text, created_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can view audit history';
  END IF;
  IF p_offset IS NULL OR p_limit IS NULL OR p_offset < 0 OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Invalid pagination';
  END IF;
  RETURN QUERY
    SELECT a.id, a.actor_user_id, a.event_type, a.entity_type, a.entity_id,
      COALESCE(NULLIF(a.payload->>'reason', ''), NULLIF(a.payload->>'notes', ''),
        NULLIF(a.payload->>'review_notes', '')), a.created_at
    FROM public.audit_log a
    WHERE COALESCE(trim(p_search), '') = '' OR
      strpos(lower(concat_ws(' ', a.id::text, a.actor_user_id::text, a.event_type,
        a.entity_type, a.entity_id, a.payload->>'reason', a.payload->>'notes',
        a.payload->>'review_notes')), lower(trim(p_search))) > 0
    ORDER BY a.created_at DESC, a.id DESC
    OFFSET p_offset LIMIT p_limit;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_audit_history(text, integer, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_audit_history(text, integer, integer) TO authenticated;
COMMIT;
