-- Run only on a disposable database with synthetic users.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('authenticated','public.save_manager_application_draft_unchecked(jsonb)','EXECUTE') OR has_function_privilege('authenticated','public.submit_manager_application_unchecked(jsonb)','EXECUTE') THEN RAISE EXCEPTION 'unchecked endpoints exposed'; END IF;
END $$;
SELECT set_config('test.separation_user',gen_random_uuid()::text,true);
SELECT set_config('request.jwt.claim.sub',current_setting('test.separation_user'),true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM public.save_manager_application_draft('{}'::jsonb); RAISE EXCEPTION 'unapproved user saved property';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Manager access must be approved%' THEN RAISE; END IF; END;
 BEGIN PERFORM public.submit_manager_application('{}'::jsonb); RAISE EXCEPTION 'unapproved user submitted property';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Manager access must be approved%' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
ROLLBACK;
