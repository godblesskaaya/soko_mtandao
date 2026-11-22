-- In-app notifications are generated only from authoritative case activity.
-- New cases go to current system admins; later significant status changes go
-- to the assigned admin, or to all current admins when the case is unassigned.
BEGIN;
CREATE TABLE public.admin_case_notifications (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  activity_id bigint NOT NULL REFERENCES public.admin_case_activity(id),
  recipient_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at timestamptz,
  UNIQUE(activity_id, recipient_id)
);
CREATE INDEX admin_case_notifications_inbox_idx
  ON public.admin_case_notifications(recipient_id, created_at DESC, id DESC);
CREATE INDEX admin_case_notifications_unread_idx
  ON public.admin_case_notifications(recipient_id, activity_id) WHERE read_at IS NULL;
CREATE INDEX IF NOT EXISTS admin_disputes_booking_idx ON public.disputes(booking_id, id);
ALTER TABLE public.admin_case_notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.admin_case_notifications FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.notify_admin_case_activity()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_owner uuid;
  v_booking uuid;
BEGIN
  -- Notes are deliberately excluded; clients cannot trigger arbitrary alerts.
  IF NEW.event_type <> 'created' AND NOT (
    NEW.event_type = 'status_changed' AND NEW.previous_status IS DISTINCT FROM NEW.new_status
    AND ((NEW.case_type = 'dispute' AND NEW.new_status IN ('resolved', 'rejected'))
      OR (NEW.case_type = 'refund' AND NEW.new_status IN ('processed', 'failed')))
  ) THEN RETURN NEW; END IF;

  -- A single unread alert per booking and recipient represents all newly
  -- submitted disputes for that booking. Serialize concurrent submissions
  -- before the unread check; legitimate disputes still enter the queue.
  IF NEW.event_type = 'created' AND NEW.case_type = 'dispute' THEN
    SELECT d.booking_id INTO v_booking FROM public.disputes d WHERE d.id = NEW.case_id;
    IF v_booking IS NOT NULL THEN
      PERFORM pg_advisory_xact_lock(hashtextextended('dispute_notification:' || v_booking::text, 0));
    END IF;
  END IF;

  SELECT assigned_to INTO v_owner FROM public.admin_case_assignments
    WHERE case_type = NEW.case_type AND case_id = NEW.case_id;
  IF NEW.event_type = 'status_changed' AND v_owner IS NOT NULL
      AND public.is_system_admin(v_owner) THEN
    INSERT INTO public.admin_case_notifications(activity_id, recipient_id)
    VALUES (NEW.id, v_owner) ON CONFLICT DO NOTHING;
  ELSE
    INSERT INTO public.admin_case_notifications(activity_id, recipient_id)
    SELECT DISTINCT NEW.id, admins.user_id FROM public.user_roles_view admins
    WHERE lower(replace(admins.role, '_', '')) = 'systemadmin'
      AND (v_booking IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.admin_case_notifications previous_notification
        JOIN public.admin_case_activity previous_activity
          ON previous_activity.id = previous_notification.activity_id
        JOIN public.disputes previous_dispute ON previous_dispute.id = previous_activity.case_id
        WHERE previous_notification.recipient_id = admins.user_id
          AND previous_notification.read_at IS NULL
          AND previous_activity.case_type = 'dispute'
          AND previous_activity.event_type = 'created'
          AND previous_dispute.booking_id = v_booking
      ))
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.notify_admin_case_activity() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER admin_case_activity_notify AFTER INSERT ON public.admin_case_activity
  FOR EACH ROW EXECUTE FUNCTION public.notify_admin_case_activity();

CREATE FUNCTION public.admin_case_inbox(p_offset integer DEFAULT 0, p_limit integer DEFAULT 26)
RETURNS TABLE(notification_id bigint, case_type text, case_id uuid, event_type text,
  new_status text, created_at timestamptz, read_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can view notifications';
  END IF;
  IF p_offset IS NULL OR p_offset < 0 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Invalid pagination';
  END IF;
  RETURN QUERY SELECT n.id, a.case_type, a.case_id, a.event_type, a.new_status,
    n.created_at, n.read_at FROM public.admin_case_notifications n
    JOIN public.admin_case_activity a ON a.id = n.activity_id
    WHERE n.recipient_id = auth.uid()
    ORDER BY n.created_at DESC, n.id DESC OFFSET p_offset LIMIT p_limit;
END;
$$;
CREATE FUNCTION public.mark_admin_case_notification_read(p_notification_id bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can update notifications';
  END IF;
  UPDATE public.admin_case_notifications SET read_at = COALESCE(read_at, now())
    WHERE id = p_notification_id AND recipient_id = auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'Notification not found'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_case_inbox(integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.mark_admin_case_notification_read(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_case_inbox(integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.mark_admin_case_notification_read(bigint) TO authenticated;
COMMIT;
