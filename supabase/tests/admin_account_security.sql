-- Run after migrations against a disposable Supabase database with psql -v ON_ERROR_STOP=1.
-- Privilege checks cover direct REST/RPC access independently of RLS policies.
BEGIN;
DO $$
BEGIN
  IF has_function_privilege('anon', 'public.log_audit_event(text,text,text,jsonb,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.log_audit_event(text,text,text,jsonb,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Clients can forge authoritative audit events';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.log_audit_event(text,text,text,jsonb,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Service role cannot write audit events';
  END IF;
  IF has_function_privilege('anon', 'public.log_client_auth_event(text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.log_client_auth_event(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Client auth telemetry permissions are incorrect';
  END IF;
  IF has_function_privilege('anon', 'public.admin_search_accounts(text,integer,integer,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous clients can search accounts';
  END IF;
  IF has_table_privilege('authenticated', 'public.kyc_profiles', 'INSERT')
     OR has_table_privilege('authenticated', 'public.kyc_profiles', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.operator_applications', 'INSERT')
     OR has_table_privilege('authenticated', 'public.operator_applications', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.hotel_onboarding_drafts', 'INSERT')
     OR has_table_privilege('authenticated', 'public.hotel_onboarding_drafts', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.hotel_onboarding_drafts', 'DELETE')
     OR has_table_privilege('authenticated', 'public.kyc_documents', 'INSERT')
     OR has_table_privilege('authenticated', 'public.kyc_documents', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.kyc_documents', 'DELETE') THEN
    RAISE EXCEPTION 'Authenticated clients can bypass the review RPCs';
  END IF;
END;
$$;
ROLLBACK;
