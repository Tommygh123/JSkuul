create table public.school_number_settings(institution_id uuid primary key references public.institutions, prefix text not null default 'JS', format text not null default 'year', digits integer not null default 4);
alter table public.school_number_settings enable row level security;
create policy owner_number_settings on public.school_number_settings for all to authenticated using(public.is_school_owner(institution_id)) with check(public.is_school_owner(institution_id));
alter table public.school_number_settings add check(prefix ~ '^[A-Z0-9]{1,12}$' and format in ('year','short','simple') and digits between 3 and 6);
grant select,insert,update on public.school_number_settings to authenticated;
create function public.school_number_preview(i uuid,n bigint) returns text language sql stable security definer set search_path='' as $$ select coalesce(s.prefix,'JS')||case coalesce(s.format,'year') when 'year' then '-'||extract(year from current_date)::text when 'short' then '-'||right(extract(year from current_date)::text,2) else '' end||'-'||lpad(n::text,greatest(length(n::text),coalesce(s.digits,4)),'0') from (select 1) x left join public.school_number_settings s on s.institution_id=i where public.is_school_owner(i) $$;
revoke all on function public.school_number_preview(uuid,bigint) from public,anon;
grant execute on function public.school_number_preview(uuid,bigint) to authenticated;
create function public.school_set_user_status(i uuid,u uuid,s text) returns void language plpgsql security definer set search_path='' as $$ begin
if not public.is_school_owner(i) or s not in ('active','suspended') then raise exception 'Not authorized'; end if;
update public.institution_users m set status=s from public.roles r where m.institution_id=i and m.user_id=u and r.id=m.role_id and r.code<>'owner';
if not found then raise exception 'User unavailable or protected'; end if;
insert into public.school_access_audit(institution_id,actor,target,action,detail) values(i,auth.uid(),u,'status_update',jsonb_build_object('status',s)); end $$;
revoke all on function public.school_set_user_status(uuid,uuid,text) from public,anon;
grant execute on function public.school_set_user_status(uuid,uuid,text) to authenticated;
create or replace function public.school_enroll(i uuid, student jsonb, guardian jsonb, existing_guardian uuid default null) returns text language plpgsql security definer set search_path='' as $$
declare sid uuid; gid uuid; cat text; num text; begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
select category into cat from public.school_classes where institution_id=i and id=(student->>'class')::uuid;
if cat is null or nullif(trim(student->>'name'),'') is null then raise exception 'Student name and class required'; end if;
if not exists(select 1 from public.school_records where institution_id=i and kind='year' and id::text=student->>'year') then raise exception 'Select academic year'; end if;
if coalesce(student->>'section','')<>'' and not exists(select 1 from public.school_records where institution_id=i and kind='section' and id::text=student->>'section' and data->>'class'=student->>'class') then raise exception 'Invalid section'; end if;
if coalesce(student->>'programme','')<>'' and (cat<>'shs' or not exists(select 1 from public.school_records where institution_id=i and kind='programme' and id::text=student->>'programme')) then raise exception 'Invalid programme'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(i::text,29)); loop num:=public.school_number_preview(i,nextval('public.school_admission_seq'::regclass)); exit when not exists(select 1 from public.school_records where institution_id=i and kind='student' and data->>'number'=num); end loop;
insert into public.school_records(institution_id,kind,data) values(i,'student',student||jsonb_build_object('number',num,'category',cat,'status','active')) returning id into sid;
if existing_guardian is not null then select id into gid from public.school_records where institution_id=i and kind='guardian' and id=existing_guardian; if gid is null then raise exception 'Invalid guardian'; end if;
else if nullif(trim(guardian->>'name'),'') is null then raise exception 'Guardian name required'; end if;
insert into public.school_records(institution_id,kind,data) values(i,'guardian',guardian||jsonb_build_object('student',sid)) returning id into gid; end if;
insert into public.school_guardian_links(institution_id,guardian_id,student_id,relationship) values(i,gid,sid,coalesce(nullif(guardian->>'relationship',''),'guardian'));
return num; end $$;
