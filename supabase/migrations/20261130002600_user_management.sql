-- Owner-managed appointments; operational permissions remain owner-only.
create table public.school_user_categories(institution_id uuid not null, user_id uuid not null, category text not null, primary key(institution_id,user_id,category), foreign key(institution_id,user_id) references public.institution_users(institution_id,user_id) on delete cascade, foreign key(institution_id,category) references public.school_categories on delete cascade);
create table public.school_access_audit(id uuid primary key default gen_random_uuid(), institution_id uuid not null references public.institutions, actor uuid not null, target uuid not null, action text not null, detail jsonb not null, created_at timestamptz not null default now());
alter table public.school_user_categories enable row level security;
alter table public.school_access_audit enable row level security;
revoke all on public.school_user_categories,public.school_access_audit from anon,authenticated;
create function public.school_my_access(i uuid) returns jsonb language sql stable security definer set search_path='' as $$ select jsonb_build_object('role',r.code,'categories',coalesce((select jsonb_agg(c.category) from public.school_user_categories c where c.institution_id=i and c.user_id=auth.uid()),'[]'::jsonb)) from public.institution_users u join public.roles r on r.id=u.role_id and r.institution_id=i where u.institution_id=i and u.user_id=auth.uid() and r.is_active and public.is_institution_member(i) $$;
create function public.school_user_directory(i uuid) returns table(user_id uuid,email text,display_name text,role text,status text,categories text[]) language plpgsql security definer set search_path='' as $$ begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
return query select u.user_id,a.email::text,coalesce(nullif(p.display_name,''),nullif(concat_ws(' ',p.first_name,p.last_name),''),nullif(a.raw_user_meta_data->>'full_name',''),a.email)::text,r.code,u.status,array(select c.category from public.school_user_categories c where c.institution_id=i and c.user_id=u.user_id order by c.category) from public.institution_users u join auth.users a on a.id=u.user_id left join public.profiles p on p.id=u.user_id left join public.roles r on r.id=u.role_id where u.institution_id=i order by a.email;
end $$;
create function public.school_appoint_user(i uuid,p_email text,p_role text,p_categories text[],p_status text) returns void language plpgsql security definer set search_path='' as $$ declare uid uuid; rid uuid; begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
if p_role is null or p_role not in ('deputy_owner','administrator','category_head','admissions','teacher','accountant','cashier','auditor','librarian') or p_status is null or p_status not in ('active','suspended') then raise exception 'Invalid role or status'; end if;
if coalesce(cardinality(p_categories),0)=0 or exists(select 1 from unnest(p_categories) c where c is null or not exists(select 1 from public.school_categories s where s.institution_id=i and s.category=c)) then raise exception 'Select enabled categories'; end if;
select id into uid from auth.users where lower(email)=lower(trim(p_email)) and email_confirmed_at is not null;
if uid is null then raise exception 'User must register and confirm email first'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(i::text,26));
if exists(select 1 from public.institution_users u join public.roles r on r.id=u.role_id where u.institution_id=i and u.user_id=uid and r.code='owner') then raise exception 'Original owner cannot be changed'; end if;
insert into public.roles(institution_id,name,code) values(i,initcap(replace(p_role,'_',' ')),p_role) on conflict(institution_id,code) do nothing;
select id into rid from public.roles where institution_id=i and code=p_role and is_active;
if rid is null then raise exception 'Role disabled'; end if;
insert into public.institution_users(institution_id,user_id,role_id,status) values(i,uid,rid,p_status) on conflict(institution_id,user_id) do update set role_id=excluded.role_id,status=excluded.status;
delete from public.school_user_categories where institution_id=i and user_id=uid;
insert into public.school_user_categories select distinct i,uid,c from unnest(p_categories) c;
insert into public.school_access_audit(institution_id,actor,target,action,detail) values(i,auth.uid(),uid,'appointment',jsonb_build_object('role',p_role,'status',p_status,'categories',p_categories));
end $$;
create function public.school_access_history(i uuid) returns setof public.school_access_audit language plpgsql security definer set search_path='' as $$ begin if not public.is_school_owner(i) then raise exception 'Owner required'; end if; return query select * from public.school_access_audit where institution_id=i order by created_at desc limit 200; end $$;
revoke all on function public.school_my_access(uuid),public.school_user_directory(uuid),public.school_appoint_user(uuid,text,text,text[],text),public.school_access_history(uuid) from public;
grant execute on function public.school_my_access(uuid),public.school_user_directory(uuid),public.school_appoint_user(uuid,text,text,text[],text),public.school_access_history(uuid) to authenticated;
-- Restrict category metadata for appointed staff; no new operational grants.
create function public.school_category_access(i uuid,c text) returns boolean language sql stable security definer set search_path='' as $$ select public.is_school_owner(i) or (public.is_institution_member(i) and exists(select 1 from public.school_user_categories a where a.institution_id=i and a.user_id=auth.uid() and a.category=c)) $$;
revoke all on function public.school_category_access(uuid,text) from public;
grant execute on function public.school_category_access(uuid,text) to authenticated;
do $$ declare t text; begin foreach t in array array['school_categories','school_classes','school_learning_areas'] loop execute format('drop policy tenant_read on public.%I',t); execute format('create policy tenant_read on public.%I for select to authenticated using(public.school_category_access(institution_id,category) or public.is_platform_admin())',t); end loop; end $$;
