\set ON_ERROR_STOP on
BEGIN;
DO $$ BEGIN
  IF (SELECT status FROM public.property_due_diligence WHERE hotel_id='10000000-0000-4000-8000-000000000001') <> 'legacy_approved' OR (SELECT status FROM public.property_due_diligence WHERE hotel_id='10000000-0000-4000-8000-000000000002') <> 'draft' THEN RAISE EXCEPTION 'legacy backfill classification failed'; END IF;
END $$;
SELECT set_config('test.manager', gen_random_uuid()::text,true),set_config('test.admin',gen_random_uuid()::text,true),set_config('test.other',gen_random_uuid()::text,true),set_config('test.hotel',gen_random_uuid()::text,true),set_config('test.evidence',gen_random_uuid()::text,true),set_config('test.room',gen_random_uuid()::text,true),set_config('test.offer',gen_random_uuid()::text,true);
INSERT INTO auth.users(id) SELECT id::uuid FROM (VALUES(current_setting('test.manager')),(current_setting('test.admin')),(current_setting('test.other'))) AS x(id);
INSERT INTO public.roles VALUES(current_setting('test.manager')::uuid,'hotel_admin'),(current_setting('test.admin')::uuid,'system_admin');
INSERT INTO public.kyc_profiles(id,user_id,status) VALUES(gen_random_uuid(),current_setting('test.manager')::uuid,'approved');
SELECT set_config('request.jwt.claim.sub',current_setting('test.other'),true);
DO $$ BEGIN
  BEGIN INSERT INTO public.hotels(id,manager_user_id,name) VALUES(gen_random_uuid(),current_setting('test.other')::uuid,'Unauthorized'); RAISE EXCEPTION 'non-manager created property';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Approved manager access%' THEN RAISE; END IF; END;
END $$;
SELECT set_config('request.jwt.claim.sub',current_setting('test.manager'),true);
INSERT INTO public.hotels(id,manager_user_id,name,address,city,region,country,phone_number,email,location,total_rooms) VALUES(current_setting('test.hotel')::uuid,current_setting('test.manager')::uuid,'Test','Address','City','Region','TZ','+255700000000','test@example.invalid','geometry',1);
SELECT set_config('request.jwt.claim.sub','',true);
SET LOCAL ROLE anon;
DO $$ BEGIN IF EXISTS(SELECT 1 FROM public.hotels WHERE id=current_setting('test.hotel')::uuid) THEN RAISE EXCEPTION 'anonymous direct read exposed draft'; END IF; END $$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub',current_setting('test.manager'),true);
DO $$ DECLARE h uuid:=current_setting('test.hotel')::uuid; BEGIN
  IF public.hotel_is_public(h) OR EXISTS(SELECT 1 FROM public.get_public_hotel(h)) THEN RAISE EXCEPTION 'draft is public'; END IF;
  IF COALESCE((public.create_booking(jsonb_build_array(jsonb_build_object('hotel_id',h,'items',jsonb_build_array(jsonb_build_object('room_id',gen_random_uuid(),'offering_id',gen_random_uuid())))),'{}',gen_random_uuid())->>'success')::boolean,true) THEN RAISE EXCEPTION 'draft bookable'; END IF;
END $$;
SELECT public.save_property_due_diligence(current_setting('test.hotel')::uuid,'owner','Owner authority','[{"name":"Owner","entity_type":"person","control_description":"owner"}]'::jsonb,1);
SELECT public.begin_property_authority_evidence(current_setting('test.hotel')::uuid,current_setting('test.evidence')::uuid,'authority','image/jpeg');
INSERT INTO storage.objects(bucket_id,name,metadata) SELECT 'kyc-documents',object_path,'{"size":100,"mimetype":"image/jpeg"}'::jsonb FROM public.property_authority_evidence WHERE request_id=current_setting('test.evidence')::uuid;
SELECT public.attach_property_authority_evidence((SELECT id FROM public.property_authority_evidence WHERE request_id=current_setting('test.evidence')::uuid),2);
SELECT public.submit_property_due_diligence(current_setting('test.hotel')::uuid,3);
SELECT set_config('request.jwt.claim.sub',current_setting('test.admin'),true);
SELECT public.review_property_due_diligence(current_setting('test.hotel')::uuid,'approved','manual','ref','checked',NULL,4);
DO $$ BEGIN IF public.hotel_is_public(current_setting('test.hotel')::uuid) THEN RAISE EXCEPTION 'property without inventory is public'; END IF; END $$;
INSERT INTO public.offerings(id,hotel_id,title,price,is_available) VALUES(current_setting('test.offer')::uuid,current_setting('test.hotel')::uuid,'Room',100,true);
INSERT INTO public.hotel_rooms(id,hotel_id,offering_id,is_active) VALUES(current_setting('test.room')::uuid,current_setting('test.hotel')::uuid,current_setting('test.offer')::uuid,true);
SELECT set_config('request.jwt.claim.sub','',true);
SET LOCAL ROLE anon;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM public.hotels WHERE id=current_setting('test.hotel')::uuid) THEN RAISE EXCEPTION 'anonymous cannot read approved property'; END IF; END $$;
RESET ROLE;
DO $$ DECLARE h uuid:=current_setting('test.hotel')::uuid; BEGIN
  IF NOT public.hotel_is_public(h) OR NOT EXISTS(SELECT 1 FROM public.get_public_hotel(h)) THEN RAISE EXCEPTION 'completed property not visible'; END IF;
  IF NOT COALESCE((public.create_booking(jsonb_build_array(jsonb_build_object('hotel_id',h,'items',jsonb_build_array(jsonb_build_object('room_id',current_setting('test.room'),'offering_id',current_setting('test.offer'))))),'{}',gen_random_uuid())->>'success')::boolean,false) THEN RAISE EXCEPTION 'completed property not bookable'; END IF;
  IF COALESCE((public.create_booking(jsonb_build_array(jsonb_build_object('hotel_id',h,'items',jsonb_build_array(jsonb_build_object('room_id',gen_random_uuid(),'offering_id',current_setting('test.offer'))))),'{}',gen_random_uuid())->>'success')::boolean,true) THEN RAISE EXCEPTION 'foreign room accepted'; END IF;
END $$;
UPDATE public.kyc_profiles SET status='suspended' WHERE user_id=current_setting('test.manager')::uuid;
DO $$ BEGIN IF public.hotel_is_public(current_setting('test.hotel')::uuid) THEN RAISE EXCEPTION 'property with suspended manager is public'; END IF; END $$;
UPDATE public.kyc_profiles SET status='approved' WHERE user_id=current_setting('test.manager')::uuid;
UPDATE public.hotels SET is_active=false WHERE id=current_setting('test.hotel')::uuid;
DO $$ BEGIN IF public.hotel_is_public(current_setting('test.hotel')::uuid) THEN RAISE EXCEPTION 'inactive property is public'; END IF; END $$;
ROLLBACK;
