-- Run only against a disposable migrated database. Synthetic rows roll back.
BEGIN;
SELECT set_config('test.manager_user',gen_random_uuid()::text,true), set_config('test.manager_admin',gen_random_uuid()::text,true), set_config('test.manager_other',gen_random_uuid()::text,true);
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,is_super_admin,created_at,updated_at,is_sso_user,is_anonymous)
SELECT id,'authenticated','authenticated',id::text || '@manager-test.invalid','',now(),'{}'::jsonb,'{"firstName":"Test","lastName":"User"}'::jsonb,false,now(),now(),false,false
FROM (VALUES(current_setting('test.manager_user')::uuid),(current_setting('test.manager_admin')::uuid),(current_setting('test.manager_other')::uuid)) t(id);
INSERT INTO public.user_roles(user_id,role_id) SELECT current_setting('test.manager_admin')::uuid,id FROM public.roles WHERE name='system_admin';
INSERT INTO public.kyc_profiles(user_id,status) VALUES(current_setting('test.manager_user')::uuid,'submitted');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',current_setting('test.manager_user'),true);
SELECT public.submit_manager_access_application();
DO $$ BEGIN
  IF (public.get_manager_access_application()->>'status') <> 'submitted' THEN RAISE EXCEPTION 'request not submitted'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub',current_setting('test.manager_other'),true);
DO $$ BEGIN
  BEGIN PERFORM public.review_manager_access_application(current_setting('test.manager_user')::uuid,'approved','',1); RAISE EXCEPTION 'non-admin approved';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Only system admins%' THEN RAISE; END IF; END;
END $$;
SELECT set_config('request.jwt.claim.sub',current_setting('test.manager_admin'),true);
DO $$ BEGIN
  BEGIN PERFORM public.review_manager_access_application(current_setting('test.manager_user')::uuid,'approved','',1); RAISE EXCEPTION 'unapproved KYC accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Approve manager KYC%' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
UPDATE public.kyc_profiles SET status='approved' WHERE user_id=current_setting('test.manager_user')::uuid;
SET LOCAL ROLE authenticated;
SELECT public.review_manager_access_application(current_setting('test.manager_user')::uuid,'approved','',1);
DO $$ BEGIN
  IF NOT public.user_has_role(current_setting('test.manager_user')::uuid,'hotel_admin') THEN RAISE EXCEPTION 'manager role not granted'; END IF;
  IF EXISTS (SELECT 1 FROM public.hotels WHERE manager_user_id=current_setting('test.manager_user')::uuid) THEN RAISE EXCEPTION 'manager approval created a property'; END IF;
  BEGIN PERFORM public.review_manager_access_application(current_setting('test.manager_user')::uuid,'approved','',1); RAISE EXCEPTION 'stale approval accepted';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%changed%' THEN RAISE; END IF; END;
END $$;
ROLLBACK;
