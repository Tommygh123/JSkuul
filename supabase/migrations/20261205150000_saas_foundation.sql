begin;
create table public.saas_plans(code text primary key,name text not null,monthly_price numeric(12,2) check(monthly_price>0),annual_price numeric(12,2) check(annual_price>0));
insert into public.saas_plans(code,name) values ('starter','Starter'),('professional','Professional'),('enterprise','Enterprise');
create table public.saas_subscriptions(institution_id uuid primary key references public.institutions on delete cascade,plan text not null references public.saas_plans default 'professional',state text not null default 'trial' check(state in ('trial','active','suspended')),ends_at timestamptz not null default now()+interval '14 days');
create table public.saas_audit(id bigint generated always as identity primary key,institution_id uuid references public.institutions,actor uuid not null,action text not null,details jsonb not null,created_at timestamptz default now());
alter table public.saas_plans enable row level security; alter table public.saas_subscriptions enable row level security; alter table public.saas_audit enable row level security;
revoke all on public.saas_plans,public.saas_subscriptions,public.saas_audit from public,anon,authenticated;
grant select on public.saas_plans to anon,authenticated; create policy plans_read on public.saas_plans for select using(true);
grant select on public.saas_subscriptions to authenticated; create policy subscriptions_read on public.saas_subscriptions for select to authenticated using(public.is_platform_admin() or exists(select 1 from public.institution_users u where u.institution_id=saas_subscriptions.institution_id and u.user_id=auth.uid()));
-- membership table has no direct select grant: use a protected RPC instead
 drop policy subscriptions_read on public.saas_subscriptions; create policy subscriptions_admin on public.saas_subscriptions for select to authenticated using(public.is_platform_admin());
create function public.saas_seed() returns trigger language plpgsql security definer set search_path='' as $$ begin insert into public.saas_subscriptions(institution_id) values(new.id); return new; end $$;
create trigger saas_seed after insert on public.institutions for each row execute function public.saas_seed();
insert into public.saas_subscriptions(institution_id) select id from public.institutions on conflict do nothing;
create function public.saas_my_subscriptions() returns setof public.saas_subscriptions language sql stable security definer set search_path='' as $$ select s.* from public.saas_subscriptions s where public.is_platform_admin() or exists(select 1 from public.institution_users u where u.institution_id=s.institution_id and u.user_id=auth.uid() and u.status='active') $$;
create function public.saas_manage(i uuid,p text,months integer,action text,reference text) returns void language plpgsql security definer set search_path='' as $$ begin if not public.is_platform_admin() then raise exception 'Access denied'; end if; if length(trim(coalesce(reference,'')))<5 then raise exception 'Reason/reference required'; end if; if action='renew' and months between 1 and 12 then update public.saas_subscriptions set plan=p,state='active',ends_at=greatest(now(),ends_at)+make_interval(months=>months) where institution_id=i; elsif action='suspend' then update public.saas_subscriptions set state='suspended' where institution_id=i; elsif action='reactivate' then update public.saas_subscriptions set state='active' where institution_id=i and ends_at>now(); else raise exception 'Invalid action'; end if; if not found then raise exception 'No eligible subscription'; end if; insert into public.saas_audit(institution_id,actor,action,details) values(i,auth.uid(),action,jsonb_build_object('reference',reference,'plan',p,'months',months)); end $$;
create function public.saas_price(p text,m numeric,a numeric) returns void language plpgsql security definer set search_path='' as $$ begin if not public.is_platform_admin() then raise exception 'Access denied'; end if; update public.saas_plans set monthly_price=m,annual_price=a where code=p; end $$;
create function public.saas_create_trial(p_name text,p_categories text[]) returns uuid language plpgsql security definer set search_path='' as $$
declare i uuid; r uuid; u uuid; c text; n text; begin
if auth.uid() is null then raise exception 'Sign in required'; end if; perform 1 from auth.users where id=auth.uid() and email_confirmed_at is not null for update; if not found then raise exception 'Confirm your email first'; end if; if exists(select 1 from public.institution_users where user_id=auth.uid()) then raise exception 'Account already belongs to a school'; end if;
if length(trim(coalesce(p_name,'')))=0 or coalesce(cardinality(p_categories),0)=0 or exists(select 1 from unnest(p_categories) x where x is null or x not in ('preschool','primary','jhs','shs')) then raise exception 'Invalid school or categories'; end if;
u:=auth.uid(); if u is null then raise exception 'Owner must register first'; end if;
insert into public.institutions(name,code,institution_type) values(trim(p_name), 'JS-'||gen_random_uuid()::text,case when cardinality(p_categories)>1 then 'combined' else p_categories[1] end) returning id into i;
insert into public.roles(institution_id,name,code) values(i,'School Owner','owner') returning id into r;
insert into public.institution_users(institution_id,user_id,role_id) values(i,u,r);
insert into public.institution_settings(institution_id,portal_name) values(i,'JSkull');
foreach c in array p_categories loop
insert into public.school_categories values(i,c) on conflict do nothing;
foreach n in array (case c when 'preschool' then array['Crèche','Nursery','KG1','KG2'] when 'primary' then array['Basic 1','Basic 2','Basic 3','Basic 4','Basic 5','Basic 6'] when 'jhs' then array['JHS 1','JHS 2','JHS 3'] else array['SHS 1','SHS 2','SHS 3'] end) loop insert into public.school_classes(institution_id,category,name) values(i,c,n) on conflict do nothing; end loop;
foreach n in array (case c when 'preschool' then array['Literacy','Numeracy','Communication','Physical development','Social development','Creative development'] else array['English Language','Mathematics','Science'] end) loop insert into public.school_learning_areas(institution_id,category,name) values(i,c,n) on conflict do nothing; end loop;
end loop; return i; end $$;

revoke all on function public.saas_create_trial(text,text[]),public.saas_my_subscriptions(),public.saas_manage(uuid,text,integer,text,text),public.saas_price(text,numeric,numeric),public.saas_seed() from public,anon,authenticated;
grant execute on function public.saas_create_trial(text,text[]),public.saas_my_subscriptions(),public.saas_manage(uuid,text,integer,text,text),public.saas_price(text,numeric,numeric) to authenticated;
commit;
