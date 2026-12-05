create or replace function public.school_enroll(i uuid, student jsonb, guardian jsonb, existing_guardian uuid default null) returns text language plpgsql security definer set search_path='' as $$
declare sid uuid; gid uuid; cat text; num text; begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
select category into cat from public.school_classes where institution_id=i and id=(student->>'class')::uuid;
if cat is null or nullif(trim(student->>'name'),'') is null then raise exception 'Student name and class required'; end if;
if not exists(select 1 from public.school_records where institution_id=i and kind='year' and id::text=student->>'year') then raise exception 'Select academic year'; end if;
if not exists(select 1 from public.school_records where institution_id=i and kind='term' and id::text=student->>'term' and data->>'year'=student->>'year') then raise exception 'Select a term belonging to the academic year'; end if;
if coalesce(student->>'section','')<>'' and not exists(select 1 from public.school_records where institution_id=i and kind='section' and id::text=student->>'section' and data->>'class'=student->>'class') then raise exception 'Invalid section'; end if;
if coalesce(student->>'programme','')<>'' and (cat<>'shs' or not exists(select 1 from public.school_records where institution_id=i and kind='programme' and id::text=student->>'programme')) then raise exception 'Invalid programme'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(i::text,29)); loop num:=public.school_number_preview(i,nextval('public.school_admission_seq'::regclass)); exit when not exists(select 1 from public.school_records where institution_id=i and kind='student' and data->>'number'=num); end loop;
insert into public.school_records(institution_id,kind,data) values(i,'student',student||jsonb_build_object('admission_year',student->>'year','admission_term',student->>'term','number',num,'category',cat,'status','active')) returning id into sid;
if existing_guardian is not null then select id into gid from public.school_records where institution_id=i and kind='guardian' and id=existing_guardian; if gid is null then raise exception 'Invalid guardian'; end if;
else if nullif(trim(guardian->>'name'),'') is null then raise exception 'Guardian name required'; end if;
if nullif(lower(trim(guardian->>'email')),'') is not null and exists(select 1 from public.school_records where institution_id=i and kind='guardian' and lower(trim(data->>'email'))=lower(trim(guardian->>'email'))) then raise exception 'Guardian email already registered. Select existing parent instead'; end if;
insert into public.school_records(institution_id,kind,data) values(i,'guardian',guardian||jsonb_build_object('student',sid)) returning id into gid; end if;
insert into public.school_guardian_links(institution_id,guardian_id,student_id,relationship) values(i,gid,sid,coalesce(nullif(guardian->>'relationship',''),'guardian'));
return num; end $$;

create function public.school_parent_access_list(i uuid) returns table(guardian_id uuid,enabled boolean) language sql stable security definer set search_path='' as $$ select a.guardian_id,a.enabled from public.ecd_parent_access a join public.school_records g on g.id=a.guardian_id and g.institution_id=a.institution_id where a.institution_id=i and public.is_school_owner(i) and lower(trim(g.data->>'email'))=a.email $$;
revoke all on function public.school_parent_access_list(uuid) from public,anon;
grant execute on function public.school_parent_access_list(uuid) to authenticated;
