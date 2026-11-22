-- Immutable operational activity for disputes and refunds. Activity records do
-- not execute financial transactions; refund state is captured from refunds.
CREATE TABLE IF NOT EXISTS public.admin_case_activity (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  case_type text NOT NULL CHECK (case_type IN ('dispute', 'refund')),
  case_id uuid NOT NULL,
  event_type text NOT NULL CHECK (event_type IN ('created', 'status_changed', 'note')),
  actor_user_id uuid,
  previous_status text,
  new_status text,
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS admin_case_activity_case_idx
  ON public.admin_case_activity (case_type, case_id, created_at DESC, id DESC);

ALTER TABLE public.admin_case_activity ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.admin_case_activity FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.admin_case_activity TO authenticated;
CREATE POLICY admin_case_activity_admin_select ON public.admin_case_activity
  FOR SELECT TO authenticated USING (public.is_system_admin(auth.uid()));

CREATE OR REPLACE FUNCTION public.prevent_admin_case_activity_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  RAISE EXCEPTION 'Case activity is append-only';
END;
$$;
CREATE TRIGGER admin_case_activity_immutable
  BEFORE UPDATE OR DELETE ON public.admin_case_activity
  FOR EACH ROW EXECUTE FUNCTION public.prevent_admin_case_activity_mutation();

CREATE OR REPLACE FUNCTION public.capture_admin_case_activity()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.admin_case_activity(case_type, case_id, event_type, actor_user_id, new_status)
    VALUES (TG_ARGV[0], NEW.id, 'created', auth.uid(), NEW.status);
  ELSIF OLD.status IS DISTINCT FROM NEW.status OR TG_ARGV[0] = 'dispute' THEN
    INSERT INTO public.admin_case_activity(case_type, case_id, event_type, actor_user_id, previous_status, new_status, note)
    VALUES (TG_ARGV[0], NEW.id, 'status_changed', auth.uid(), OLD.status, NEW.status,
      CASE WHEN TG_ARGV[0] = 'dispute' THEN to_jsonb(NEW)->>'admin_notes' ELSE NULL END);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.capture_admin_case_activity() FROM PUBLIC;
CREATE TRIGGER disputes_case_activity AFTER INSERT OR UPDATE OF status ON public.disputes
  FOR EACH ROW EXECUTE FUNCTION public.capture_admin_case_activity('dispute');
CREATE TRIGGER refunds_case_activity AFTER INSERT OR UPDATE OF status ON public.refunds
  FOR EACH ROW EXECUTE FUNCTION public.capture_admin_case_activity('refund');

CREATE OR REPLACE FUNCTION public.add_admin_case_note(p_case_type text, p_case_id uuid, p_note text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_system_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Only system admins can add case notes';
  END IF;
  IF p_note IS NULL OR length(trim(p_note)) = 0 OR length(p_note) > 4000 THEN
    RAISE EXCEPTION 'Note must contain between 1 and 4000 characters';
  END IF;
  IF p_case_type = 'dispute' THEN
    IF NOT EXISTS (SELECT 1 FROM public.disputes WHERE id = p_case_id) THEN
      RAISE EXCEPTION 'Dispute not found';
    END IF;
  ELSIF p_case_type = 'refund' THEN
    IF NOT EXISTS (SELECT 1 FROM public.refunds WHERE id = p_case_id) THEN
      RAISE EXCEPTION 'Refund not found';
    END IF;
  ELSE
    RAISE EXCEPTION 'Invalid case type';
  END IF;
  INSERT INTO public.admin_case_activity(case_type, case_id, event_type, actor_user_id, note)
  VALUES (p_case_type, p_case_id, 'note', auth.uid(), trim(p_note));
END;
$$;
REVOKE ALL ON FUNCTION public.add_admin_case_note(text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_admin_case_note(text, uuid, text) TO authenticated;

-- Keep the existing dispute contract while requiring an explicit final decision.
CREATE OR REPLACE FUNCTION public.set_dispute_status(
  p_dispute_id uuid, p_status text, p_admin_notes text DEFAULT NULL
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_system_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Only system admins can update disputes';
  END IF;
  IF p_status IS NULL OR p_status NOT IN ('submitted', 'under_review', 'resolved', 'rejected') THEN
    RAISE EXCEPTION 'Invalid dispute status';
  END IF;
  IF p_status IN ('resolved', 'rejected') AND COALESCE(trim(p_admin_notes), '') = '' THEN
    RAISE EXCEPTION 'A decision reason is required';
  END IF;
  UPDATE public.disputes SET status = p_status,
    admin_notes = COALESCE(NULLIF(trim(p_admin_notes), ''), admin_notes),
    resolved_at = CASE WHEN p_status IN ('resolved', 'rejected') THEN now() ELSE NULL END,
    updated_at = now()
  WHERE id = p_dispute_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Dispute not found'; END IF;
  PERFORM public.log_audit_event(
    p_event_type => 'dispute_status_changed', p_entity_type => 'dispute',
    p_entity_id => p_dispute_id::text,
    p_payload => jsonb_build_object('status', p_status, 'notes', p_admin_notes));
END;
$$;

-- Financial tables have deliberately restricted direct privileges. Return only
-- the fields necessary for system-admin case review through guarded functions.
CREATE OR REPLACE FUNCTION public.admin_refund_detail(p_refund_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_system_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Only system admins can review refunds';
  END IF;
  SELECT jsonb_build_object('id', r.id, 'booking_id', r.booking_id,
    'payment_id', r.payment_id, 'amount', r.amount, 'currency', r.currency,
    'status', r.status, 'reason', r.reason, 'created_at', r.created_at,
    'processed_at', r.processed_at, 'sla_due_at', r.sla_due_at)
  INTO v_result FROM public.refunds r WHERE r.id = p_refund_id;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_refund_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_refund_detail(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_booking_case_context(p_booking_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_system_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Only system admins can review booking context';
  END IF;
  SELECT jsonb_build_object(
    'booking', jsonb_build_object('ticket_number', b.ticket_number,
      'customer_name', b.customer_name, 'hotel_id', b.hotel_id,
      'total_price', b.total_price, 'status', b.status, 'payment_status', b.payment_status),
    'payments', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', p.id,
      'amount', p.amount, 'currency', p.currency, 'status', p.status)
      ORDER BY p.created_at DESC) FROM public.payments p WHERE p.booking_id = b.id), '[]'::jsonb),
    'refunds', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', r.id,
      'amount', r.amount, 'currency', r.currency, 'status', r.status)
      ORDER BY r.created_at DESC) FROM public.refunds r WHERE r.booking_id = b.id), '[]'::jsonb))
  INTO v_result FROM public.bookings b WHERE b.id = p_booking_id;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.admin_booking_case_context(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_booking_case_context(uuid) TO authenticated;
