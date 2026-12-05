create or replace function public.school_appoint_user(i uuid,p_email text,p_role text,p_categories text[],p_status text,p_name text) returns void language plpgsql security definer set search_path='' as $$ declare uid uuid; rid uuid; begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
if p_role is null or (p_role not in ('deputy_owner','administrator','category_head','preschool_supervisor','admissions','teacher','accountant','cashier','auditor','librarian','nanny') and not exists(select 1 from public.roles r where r.institution_id=i and r.code=p_role and left(r.code,7)='custom_' and r.is_active)) or p_status is null or p_status not in ('active','suspended') then raise exception 'Invalid role or status'; end if;
if coalesce(cardinality(p_categories),0)=0 or exists(select 1 from unnest(p_categories) c where c is null or not exists(select 1 from public.school_categories s where s.institution_id=i and s.category=c)) then raise exception 'Select enabled categories'; end if;
if nullif(trim(p_name),'') is null or length(trim(p_name))>160 then raise exception 'Enter full name'; end if;
if p_role in ('nanny','preschool_supervisor') and p_categories is distinct from array['preschool']::text[] then raise exception 'Role is restricted to Preschool'; end if;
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



create or replace function public.ecd_role(i uuid) returns text language sql stable security definer set search_path='' as $$ select case when public.is_school_owner(i) then 'owner' else (select case when r.code='preschool_supervisor' then 'category_head' else r.code end from public.institution_users u join public.roles r on r.id=u.role_id and r.institution_id=i where u.institution_id=i and u.user_id=auth.uid() and u.status='active' and r.is_active and public.school_category_access(i,'preschool')) end $$;
create function public.ecd_staff_directory(i uuid) returns table(user_id uuid,display_name text,role text,status text,categories text[]) language plpgsql security definer set search_path='' as $$ begin if not coalesce(public.ecd_role(i) in ('owner','category_head'),false) then raise exception 'Supervisor required'; end if; return query select u.user_id,coalesce(nullif(u.school_display_name,''),'Staff member'),r.code,u.status,array['preschool']::text[] from public.institution_users u join public.roles r on r.id=u.role_id and r.institution_id=i where u.institution_id=i and u.status='active' and r.is_active and r.code in ('teacher','nanny') and exists(select 1 from public.school_user_categories c where c.institution_id=i and c.user_id=u.user_id and c.category='preschool'); end $$;
revoke all on function public.ecd_staff_directory(uuid) from public,anon;
grant execute on function public.ecd_staff_directory(uuid) to authenticated;
create policy ecd_supervisor_assign_read on public.ecd_staff_classes for select to authenticated using(public.ecd_role(institution_id)='category_head');
create policy ecd_supervisor_assign_delete on public.ecd_staff_classes for delete to authenticated using(public.ecd_role(institution_id)='category_head');
create policy ecd_supervisor_assign_insert on public.ecd_staff_classes for insert to authenticated with check(public.ecd_role(institution_id)='category_head' and exists(select 1 from public.school_classes c where c.id=class_id and c.institution_id=ecd_staff_classes.institution_id and c.category='preschool') and exists(select 1 from public.ecd_staff_directory(ecd_staff_classes.institution_id) s where s.user_id=ecd_staff_classes.user_id));
create table public.ecd_supervisor_events(id uuid primary key default gen_random_uuid(),record_id uuid not null references public.ecd_records(id),actor uuid not null default auth.uid(),action text not null check(action in ('reviewed','acknowledged','follow_up','resolved','parent_contact')),note text not null check(length(trim(note))>0),created_at timestamptz not null default now());
alter table public.ecd_supervisor_events enable row level security;
grant select,insert on public.ecd_supervisor_events to authenticated;
create policy ecd_supervisor_event_read on public.ecd_supervisor_events for select to authenticated using(exists(select 1 from public.ecd_records r where r.id=record_id and public.ecd_role(r.institution_id) in ('owner','category_head')));
create policy ecd_supervisor_event_insert on public.ecd_supervisor_events for insert to authenticated with check(actor=auth.uid() and exists(select 1 from public.ecd_records r where r.id=record_id and public.ecd_role(r.institution_id) in ('owner','category_head') and public.ecd_child_access(r.institution_id,r.child_id)));
