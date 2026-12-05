-- Existing pickup records require explicit review before use.
create function public.ecd_collector_valid(p uuid) returns boolean language sql volatile security definer set search_path='' as $$ select exists(select 1 from public.ecd_records r where r.id=p and r.kind='pickup' and r.data->>'Status'='Active' and r.observed_on <= (now() at time zone 'Africa/Accra')::date and (r.data->>'Authorization type'='Permanent' or (r.data->>'Authorization type' in ('Temporary','Single') and (now() at time zone 'Africa/Accra')::date between (r.data->>'Valid from')::date and (r.data->>'Valid until')::date))) $$;
revoke all on function public.ecd_collector_valid(uuid) from public,anon,authenticated;
create function public.ecd_save_collector(i uuid,s uuid,p uuid,details jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; old jsonb; begin
if not coalesce(public.ecd_child_access(i,s),false) or not coalesce(public.ecd_role(i) in ('owner','administrator','deputy_owner','category_head'),false) then raise exception 'Access denied'; end if;
if p is not null then select data into old from public.ecd_records where id=p and institution_id=i and child_id=s and kind='pickup' for update; if not found then raise exception 'Collector not found'; end if; if old->>'Status' in ('Used','Revoked') then raise exception 'Closed authorization cannot be changed'; end if; end if;
if coalesce(details->>'Status','') not in ('Active','Suspended','Revoked') or coalesce(details->>'Authorization type','') not in ('Permanent','Temporary','Single') or nullif(trim(details->>'Authorized person'),'') is null or nullif(trim(details->>'Relationship'),'') is null or nullif(trim(details->>'Authorization reference'),'') is null then raise exception 'Complete authorization details'; end if;
if details->>'Authorization type'<>'Permanent' and (nullif(details->>'Valid from','') is null or nullif(details->>'Valid until','') is null or (details->>'Valid from')::date>(details->>'Valid until')::date) then raise exception 'Invalid validity period'; end if;
if p is null then insert into public.ecd_records(institution_id,child_id,kind,observed_on,data,author) values(i,s,'pickup',(now() at time zone 'Africa/Accra')::date,details,auth.uid()) returning id into result; else update public.ecd_records set data=details where id=p returning id into result; end if;
insert into public.ecd_collector_audit(institution_id,child_id,collector_id,actor,previous_data,new_data) values(i,s,result,auth.uid(),old,details); return result; end $$;
create table public.ecd_collector_audit(id uuid primary key default gen_random_uuid(),institution_id uuid not null,child_id uuid not null,collector_id uuid not null,actor uuid not null,previous_data jsonb,new_data jsonb,created_at timestamptz not null default now());
alter table public.ecd_collector_audit enable row level security;
revoke all on public.ecd_collector_audit from anon,authenticated;
revoke all on function public.ecd_save_collector(uuid,uuid,uuid,jsonb) from public,anon;
grant execute on function public.ecd_save_collector(uuid,uuid,uuid,jsonb) to authenticated;
create or replace function public.ecd_pickup_options(i uuid,s uuid) returns table(id uuid,name text,relationship text) language sql volatile security definer set search_path='' as $$ select r.id,r.data->>'Authorized person',r.data->>'Relationship' from public.ecd_records r where r.institution_id=i and r.child_id=s and r.kind='pickup' and public.ecd_collector_valid(r.id) and public.ecd_child_access(i,s) and public.ecd_role(i) in ('owner','administrator','deputy_owner','category_head','teacher','nanny') $$;
-- Prevent direct inserts of active authorizations and direct handover writes by client roles.
create policy ecd_pickup_rpc_only on public.ecd_records as restrictive for insert to authenticated with check(kind<>'pickup');
create or replace function public.ecd_daily_handover(i uuid,s uuid,action text,person text default '',pickup uuid default null) returns void language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Accra')::date; tm text:=to_char(now() at time zone 'Africa/Accra','HH24:MI'); olddata jsonb; p jsonb; patch jsonb;
begin
if not coalesce(public.ecd_child_access(i,s),false) or not coalesce(public.ecd_role(i) in ('owner','administrator','deputy_owner','category_head','teacher','nanny'),false) then raise exception 'Access denied'; end if;
perform pg_advisory_xact_lock(hashtextextended(i::text||s::text||d::text,0));
select data into olddata from public.ecd_records where institution_id=i and child_id=s and observed_on=d and kind='care' order by created_at desc,id desc limit 1;
if action='in' then
if nullif(olddata->>'Arrival time','') is not null then raise exception 'Already checked in'; end if;
if nullif(trim(person),'') is null then raise exception 'Enter the person bringing the child'; end if;
patch:=jsonb_build_object('Attendance','Present','Arrival time',tm,'Brought by',trim(person));
elsif action='out' then
if nullif(olddata->>'Arrival time','') is null or nullif(olddata->>'Departure time','') is not null then raise exception 'Child must be checked in and not already collected'; end if;
select data into p from public.ecd_records where id=pickup and institution_id=i and child_id=s and kind='pickup' and public.ecd_collector_valid(id) for update;
if p is null or nullif(trim(p->>'Authorized person'),'') is null or nullif(trim(p->>'Authorization reference'),'') is null then raise exception 'Recorded pickup authorization required'; end if;
if p->>'Authorization type'='Single' then update public.ecd_records set data=data||jsonb_build_object('Status','Used') where id=pickup; end if;
patch:=jsonb_build_object('Departure time',tm,'Collected by',p->>'Authorized person','Pickup authorization',pickup);
else raise exception 'Invalid action'; end if;
insert into public.ecd_records(institution_id,child_id,kind,observed_on,data,author) values(i,s,'care',d,patch,auth.uid());
end $$;

notify pgrst,'reload schema';
