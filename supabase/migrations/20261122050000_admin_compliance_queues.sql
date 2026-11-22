-- The backing views expose platform-wide information and are not client APIs.
-- Access them only through explicitly authorized, bounded admin functions.
REVOKE ALL ON public.refund_sla_tracker_view FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.admin_investigation_queue_view FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_refund_queue(
  p_search text DEFAULT '', p_status text DEFAULT 'all',
  p_offset integer DEFAULT 0, p_limit integer DEFAULT 21
) RETURNS SETOF public.refund_sla_tracker_view
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can view refunds';
  END IF;
  IF p_offset IS NULL OR p_limit IS NULL OR p_offset < 0 OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Invalid pagination';
  END IF;
  IF p_status IS NULL OR p_status NOT IN ('all', 'breached', 'pending', 'processed', 'failed') THEN
    RAISE EXCEPTION 'Invalid refund status';
  END IF;
  RETURN QUERY
    SELECT r.* FROM public.refund_sla_tracker_view r
    WHERE (p_status = 'all' OR (p_status = 'breached' AND r.is_breached) OR r.status = p_status)
      AND (COALESCE(trim(p_search), '') = '' OR
        strpos(lower(concat_ws(' ', r.id::text, r.booking_id::text, r.payment_id::text)), lower(trim(p_search))) > 0)
    ORDER BY r.sla_due_at ASC NULLS LAST, r.id ASC
    OFFSET p_offset LIMIT p_limit;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_refund_queue(text, text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_refund_queue(text, text, integer, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_investigation_queue(
  p_search text DEFAULT '', p_offset integer DEFAULT 0, p_limit integer DEFAULT 21
) RETURNS SETOF public.admin_investigation_queue_view
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can view investigations';
  END IF;
  IF p_offset IS NULL OR p_limit IS NULL OR p_offset < 0 OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Invalid pagination';
  END IF;
  RETURN QUERY
    SELECT a.* FROM public.admin_investigation_queue_view a
    WHERE COALESCE(trim(p_search), '') = '' OR
      strpos(lower(concat_ws(' ', a.event_type, a.entity_type, a.entity_id, a.actor_user_id::text)), lower(trim(p_search))) > 0
    ORDER BY a.created_at DESC, a.id DESC
    OFFSET p_offset LIMIT p_limit;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_investigation_queue(text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_investigation_queue(text, integer, integer) TO authenticated;
