-- Narrow, administrator-only payout review surface. Destination numbers never
-- leave this function unmasked.
BEGIN;

CREATE OR REPLACE FUNCTION public.admin_payout_accounts(
  p_search text DEFAULT '',
  p_status text DEFAULT 'pending',
  p_offset integer DEFAULT 0,
  p_limit integer DEFAULT 25,
  p_account_id uuid DEFAULT NULL
)
RETURNS TABLE (
  id uuid, hotel_id uuid, hotel_name text, manager_user_id uuid,
  kyc_status text, provider_type text, provider_name text, account_name text,
  destination_masked text, currency text, country_code text,
  verification_status text, verification_notes text, verified_at timestamptz,
  verified_by uuid, updated_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can view payout accounts';
  END IF;
  IF p_offset IS NULL OR p_limit IS NULL OR p_offset < 0 OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Invalid pagination';
  END IF;
  RETURN QUERY
    SELECT a.id, a.hotel_id, h.name::text, h.manager_user_id,
      kp.status::text, a.provider_type::text, a.provider_name::text,
      a.account_name::text,
      CASE WHEN COALESCE(a.account_number, a.mobile_number) IS NULL THEN NULL
           WHEN length(COALESCE(a.account_number, a.mobile_number)) <= 4 THEN '••••'
           ELSE '••••' || right(COALESCE(a.account_number, a.mobile_number), 4) END,
      a.currency::text, a.country_code::text, a.verification_status::text,
      a.verification_notes::text, a.verified_at, a.verified_by, a.updated_at
    FROM public.hotel_payout_accounts a
    JOIN public.hotels h ON h.id = a.hotel_id
    LEFT JOIN public.kyc_profiles kp ON kp.user_id = h.manager_user_id
    WHERE (p_account_id IS NULL OR a.id = p_account_id)
      AND (COALESCE(p_status, '') = '' OR a.verification_status = p_status)
      AND (COALESCE(trim(p_search), '') = '' OR
        strpos(lower(concat_ws(' ', h.name, a.account_name, a.provider_name,
          a.id::text, a.hotel_id::text)), lower(trim(p_search))) > 0)
    ORDER BY a.updated_at DESC, a.id DESC
    OFFSET p_offset LIMIT p_limit;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_payout_account(
  p_account_id uuid, p_status text, p_notes text, p_expected_updated_at timestamptz
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_updated_at timestamptz;
BEGIN
  IF NOT COALESCE(public.is_system_admin(auth.uid()), false) THEN
    RAISE EXCEPTION 'Only system admins can review payout accounts';
  END IF;
  IF p_status NOT IN ('approved', 'rejected', 'suspended') OR p_status IS NULL THEN
    RAISE EXCEPTION 'Invalid payout account review status';
  END IF;
  IF p_status IN ('rejected', 'suspended') AND NULLIF(trim(p_notes), '') IS NULL THEN
    RAISE EXCEPTION 'A reason is required for rejection or suspension';
  END IF;
  SELECT a.updated_at INTO v_updated_at
    FROM public.hotel_payout_accounts a WHERE a.id = p_account_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Payout account not found'; END IF;
  IF p_expected_updated_at IS NULL OR v_updated_at IS DISTINCT FROM p_expected_updated_at THEN
    RAISE EXCEPTION 'Payout account changed since it was loaded. Refresh and review it again.';
  END IF;
  PERFORM public.review_hotel_payout_account(p_account_id, p_status, p_notes);
  PERFORM public.log_audit_event(
    p_event_type => 'payout_account_decision',
    p_entity_type => 'hotel_payout_account',
    p_entity_id => p_account_id::text,
    p_payload => jsonb_build_object('status', p_status, 'notes', NULLIF(trim(p_notes), '')),
    p_actor_user_id => auth.uid()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_payout_accounts(text, text, integer, integer, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_review_payout_account(uuid, text, text, timestamptz) FROM PUBLIC, anon;
-- The guarded wrapper requires a current version and a reason for adverse
-- decisions; authenticated clients must not bypass it through the older RPC.
REVOKE EXECUTE ON FUNCTION public.review_hotel_payout_account(uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_payout_accounts(text, text, integer, integer, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_payout_account(uuid, text, text, timestamptz) TO authenticated;
COMMIT;
