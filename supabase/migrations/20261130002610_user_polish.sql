alter table public.institution_users add column if not exists school_display_name text;
create or replace function public.school_user_directory(i uuid) returns table(user_id uuid,email text,display_name text,role text,status text,categories text[]) language plpgsql security definer set search_path='' as $$ begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
return query select u.user_id,a.email::text,coalesce(nullif(u.school_display_name,''),nullif(nullif(p.display_name,''),a.email),nullif(concat_ws(' ',p.first_name,p.last_name),''),nullif(a.raw_user_meta_data->>'full_name',''),'Name not set')::text,r.code,u.status,array(select c.category from public.school_user_categories c where c.institution_id=i and c.user_id=u.user_id order by c.category) from public.institution_users u join auth.users a on a.id=u.user_id left join public.profiles p on p.id=u.user_id left join public.roles r on r.id=u.role_id where u.institution_id=i order by a.email;
end $$;
create function public.school_appoint_user(i uuid,p_email text,p_role text,p_categories text[],p_status text,p_name text) returns void language plpgsql security definer set search_path='' as $$ declare uid uuid; rid uuid; begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
if p_role is null or p_role not in ('deputy_owner','administrator','category_head','admissions','teacher','accountant','cashier','auditor','librarian','nanny') or p_status is null or p_status not in ('active','suspended') then raise exception 'Invalid role or status'; end if;
if coalesce(cardinality(p_categories),0)=0 or exists(select 1 from unnest(p_categories) c where c is null or not exists(select 1 from public.school_categories s where s.institution_id=i and s.category=c)) then raise exception 'Select enabled categories'; end if;
if nullif(trim(p_name),'') is null or length(trim(p_name))>160 then raise exception 'Enter full name'; end if;
if p_role='nanny' and p_categories is distinct from array['preschool']::text[] then raise exception 'Nanny is restricted to Preschool'; end if;
select id into uid from auth.users where lower(email)=lower(trim(p_email)) and email_confirmed_at is not null;
if uid is null then raise exception 'User must register and confirm email first'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(i::text,26));
if exists(select 1 from public.institution_users u join public.roles r on r.id=u.role_id where u.institution_id=i and u.user_id=uid and r.code='owner') then raise exception 'Original owner cannot be changed'; end if;
insert into public.roles(institution_id,name,code) values(i,initcap(replace(p_role,'_',' ')),p_role) on conflict(institution_id,code) do nothing;
select id into rid from public.roles where institution_id=i and code=p_role and is_active;
if rid is null then raise exception 'Role disabled'; end if;
insert into public.institution_users(institution_id,user_id,role_id,status,school_display_name) values(i,uid,rid,p_status,trim(p_name)) on conflict(institution_id,user_id) do update set role_id=excluded.role_id,status=excluded.status,school_display_name=excluded.school_display_name;
delete from public.school_user_categories where institution_id=i and user_id=uid;
insert into public.school_user_categories select distinct i,uid,c from unnest(p_categories) c;
insert into public.school_access_audit(institution_id,actor,target,action,detail) values(i,auth.uid(),uid,'appointment',jsonb_build_object('role',p_role,'status',p_status,'categories',p_categories,'name',trim(p_name)));
end $$;

create function public.school_rename_user(i uuid,p_user uuid,p_name text) returns void language plpgsql security definer set search_path='' as $$ begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
if nullif(trim(p_name),'') is null or length(trim(p_name))>160 then raise exception 'Enter full name'; end if;
update public.institution_users set school_display_name=trim(p_name) where institution_id=i and user_id=p_user;
if not found then raise exception 'User not found'; end if;
insert into public.school_access_audit(institution_id,actor,target,action,detail) values(i,auth.uid(),p_user,'name_update',jsonb_build_object('name',trim(p_name)));
end $$;
revoke all on function public.school_appoint_user(uuid,text,text,text[],text),public.school_appoint_user(uuid,text,text,text[],text,text),public.school_rename_user(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.school_appoint_user(uuid,text,text,text[],text,text),public.school_rename_user(uuid,uuid,text) to authenticated;
