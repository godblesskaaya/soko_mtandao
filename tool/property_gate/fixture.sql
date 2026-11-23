CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA auth; CREATE SCHEMA storage; CREATE SCHEMA extensions;
CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('request.jwt.claim.role', true),'') $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
CREATE FUNCTION storage.foldername(text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$ SELECT string_to_array($1,'/') $$;
CREATE DOMAIN public.geography AS text; CREATE DOMAIN public.geometry AS text;
CREATE FUNCTION public.ST_MakeEnvelope(double precision,double precision,double precision,double precision,integer) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT 'geometry'::text $$;
CREATE FUNCTION public.ST_Contains(text,text) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT true $$;
CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE TABLE public.roles(user_id uuid, role text);
CREATE FUNCTION public.is_system_admin(uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER AS $$ SELECT EXISTS(SELECT 1 FROM public.roles WHERE user_id=$1 AND role='system_admin') $$;
CREATE FUNCTION public.user_has_role(uuid,text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER AS $$ SELECT EXISTS(SELECT 1 FROM public.roles WHERE user_id=$1 AND role=$2) $$;
CREATE TABLE public.hotels(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),manager_user_id uuid,name text,description text,address text,city text,region text,country text,phone_number text,email text,location public.geography,total_rooms integer,rating numeric,images varchar,search_vector tsvector,is_active boolean DEFAULT true);
CREATE TABLE public.offerings(id uuid PRIMARY KEY,hotel_id uuid,title text,price numeric,max_guests integer,is_available boolean DEFAULT true);
CREATE TABLE public.hotel_rooms(id uuid PRIMARY KEY,hotel_id uuid,offering_id uuid,room_number text,is_active boolean DEFAULT true);
CREATE TABLE public.room_statuses(id uuid,room_id uuid,status text,date date);
CREATE TABLE public.kyc_profiles(id uuid,user_id uuid,status text);
CREATE TABLE public.kyc_documents(id uuid,document_url text);
CREATE TABLE storage.objects(bucket_id text,name text,metadata jsonb);
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
CREATE FUNCTION public.operator_evidence_is_attached(text) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;
CREATE FUNCTION public.log_audit_event(p_event_type text,p_entity_type text DEFAULT NULL,p_entity_id text DEFAULT NULL,p_payload jsonb DEFAULT '{}'::jsonb,p_actor_user_id uuid DEFAULT auth.uid()) RETURNS bigint LANGUAGE sql AS $$ SELECT 1::bigint $$;
CREATE FUNCTION public.create_booking(jsonb,jsonb,uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT jsonb_build_object('success',true) $$;
CREATE FUNCTION public.bookings_initiate(jsonb,jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.bookings_initiate(jsonb,jsonb,numeric) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
ALTER TABLE public.hotels ENABLE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA auth,storage TO anon,authenticated;
GRANT SELECT ON public.hotels,public.offerings,public.hotel_rooms,public.room_statuses TO anon,authenticated;
CREATE POLICY hotels_manage_own ON public.hotels FOR ALL USING (manager_user_id=auth.uid() OR public.is_system_admin(auth.uid())) WITH CHECK (manager_user_id=auth.uid() OR public.is_system_admin(auth.uid()));
-- Existing records exercise migration behavior before new inserts are gated.
INSERT INTO public.hotels(id,name,address,city,region,country,phone_number,email,location,total_rooms,is_active)
VALUES ('10000000-0000-4000-8000-000000000001','Existing complete','Address','City','Region','TZ','+255700000000','test@example.invalid','geometry',1,true),
       ('10000000-0000-4000-8000-000000000002','Existing incomplete',NULL,'City','Region','TZ','+255700000000','test@example.invalid','geometry',1,true);
