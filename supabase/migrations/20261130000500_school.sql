create table public.platform_admins(user_id uuid primary key references auth.users(id));
create table public.school_categories(institution_id uuid references public.institutions on delete cascade, category text check(category in ('preschool','primary','jhs','shs')), primary key(institution_id,category));
create table public.school_classes(id uuid primary key default gen_random_uuid(),institution_id uuid not null references public.institutions on delete cascade,category text not null,name text not null,unique(institution_id,category,name));
create table public.school_learning_areas(id uuid primary key default gen_random_uuid(),institution_id uuid not null references public.institutions on delete cascade,category text not null,name text not null,unique(institution_id,category,name));
create function public.is_platform_admin() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.platform_admins where user_id=auth.uid()) $$;
create function public.is_institution_member(i uuid) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.institution_users u join public.institutions s on s.id=u.institution_id where u.institution_id=i and u.user_id=auth.uid() and u.status='active' and s.status='active') $$;
create function public.is_school_owner(i uuid) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.institution_users u join public.roles r on r.id=u.role_id and r.institution_id=u.institution_id where u.institution_id=i and u.user_id=auth.uid() and u.status='active' and r.code='owner' and r.is_active) and public.is_institution_member(i) $$;
revoke all on function public.is_platform_admin(),public.is_institution_member(uuid),public.is_school_owner(uuid) from public;
grant execute on function public.is_platform_admin(),public.is_institution_member(uuid),public.is_school_owner(uuid) to authenticated;
do $$ declare t text; begin foreach t in array array['institutions','profiles','roles','permissions','role_permissions','institution_users','institution_features','institution_settings','platform_admins','school_categories','school_classes','school_learning_areas'] loop execute format('alter table public.%I enable row level security',t); execute format('revoke all on public.%I from anon, authenticated',t); end loop; end $$;
grant select on public.institutions,public.school_categories,public.school_classes,public.school_learning_areas to authenticated;
create policy school_read on public.institutions for select to authenticated using(public.is_institution_member(id) or public.is_platform_admin());
do $$ declare t text; begin foreach t in array array['school_categories','school_classes','school_learning_areas'] loop execute format('create policy tenant_read on public.%I for select to authenticated using(public.is_institution_member(institution_id) or public.is_platform_admin())',t); end loop; end $$;
grant insert,update,delete on public.school_classes,public.school_learning_areas to authenticated;
create policy owner_classes on public.school_classes for all to authenticated using(public.is_school_owner(institution_id)) with check(public.is_school_owner(institution_id));
create policy owner_areas on public.school_learning_areas for all to authenticated using(public.is_school_owner(institution_id)) with check(public.is_school_owner(institution_id));
create function public.create_school(p_name text,p_email text,p_categories text[]) returns uuid language plpgsql security definer set search_path='' as $$
declare i uuid; r uuid; u uuid; c text; n text; begin
if not public.is_platform_admin() then raise exception 'Platform administrator required'; end if;
if length(trim(coalesce(p_name,'')))=0 or coalesce(cardinality(p_categories),0)=0 or exists(select 1 from unnest(p_categories) x where x is null or x not in ('preschool','primary','jhs','shs')) then raise exception 'Invalid school or categories'; end if;
select id into u from auth.users where lower(email)=lower(trim(p_email)); if u is null then raise exception 'Owner must register first'; end if;
insert into public.institutions(name,code,institution_type) values(trim(p_name), 'JS-'||gen_random_uuid()::text,case when cardinality(p_categories)>1 then 'combined' else p_categories[1] end) returning id into i;
insert into public.roles(institution_id,name,code) values(i,'School Owner','owner') returning id into r;
insert into public.institution_users(institution_id,user_id,role_id) values(i,u,r);
insert into public.institution_settings(institution_id,portal_name) values(i,'JSkull');
foreach c in array p_categories loop
insert into public.school_categories values(i,c) on conflict do nothing;
foreach n in array (case c when 'preschool' then array['Crèche','Nursery','KG1','KG2'] when 'primary' then array['Basic 1','Basic 2','Basic 3','Basic 4','Basic 5','Basic 6'] when 'jhs' then array['JHS 1','JHS 2','JHS 3'] else array['SHS 1','SHS 2','SHS 3'] end) loop insert into public.school_classes(institution_id,category,name) values(i,c,n) on conflict do nothing; end loop;
foreach n in array (case c when 'preschool' then array['Literacy','Numeracy','Communication','Physical development','Social development','Creative development'] else array['English Language','Mathematics','Science'] end) loop insert into public.school_learning_areas(institution_id,category,name) values(i,c,n) on conflict do nothing; end loop;
end loop; return i; end $$;
revoke all on function public.create_school(text,text,text[]) from public;
grant execute on function public.create_school(text,text,text[]) to authenticated;
alter table public.school_classes add foreign key(institution_id,category) references public.school_categories(institution_id,category);
alter table public.school_learning_areas add foreign key(institution_id,category) references public.school_categories(institution_id,category);
