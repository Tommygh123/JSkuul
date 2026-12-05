-- Serialize daily care writes and preserve earlier fields when recording later activities.
create function public.ecd_merge_care() returns trigger language plpgsql security definer set search_path='' as $$
declare prior jsonb; begin
if new.kind <> 'care' then return new; end if;
perform pg_advisory_xact_lock(hashtextextended(new.institution_id::text||new.child_id::text||new.observed_on::text,0));
select data into prior from public.ecd_records where institution_id=new.institution_id and child_id=new.child_id and observed_on=new.observed_on and kind='care' order by created_at desc,id desc limit 1;
new.data:=coalesce(prior,'{}'::jsonb)||jsonb_strip_nulls(new.data);
if nullif(new.data->>'Arrival time','') is not null and lower(coalesce(new.data->>'Attendance','')) in ('absent','excused') then raise exception 'A checked-in child cannot be marked absent'; end if;
return new; end $$;
create trigger ecd_merge_care_before before insert on public.ecd_records for each row execute function public.ecd_merge_care();
create function public.ecd_daily_handover(i uuid,s uuid,action text,person text default '',pickup uuid default null) returns void language plpgsql security definer set search_path='' as $$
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
select data into p from public.ecd_records where id=pickup and institution_id=i and child_id=s and kind='pickup' and observed_on<=d;
if p is null or nullif(trim(p->>'Authorized person'),'') is null or nullif(trim(p->>'Authorization reference'),'') is null then raise exception 'Recorded pickup authorization required'; end if;
patch:=jsonb_build_object('Departure time',tm,'Collected by',p->>'Authorized person','Pickup authorization',pickup);
else raise exception 'Invalid action'; end if;
insert into public.ecd_records(institution_id,child_id,kind,observed_on,data,author) values(i,s,'care',d,patch,auth.uid());
end $$;
create function public.ecd_pickup_options(i uuid,s uuid) returns table(id uuid,name text,relationship text) language sql stable security definer set search_path='' as $$ select r.id,r.data->>'Authorized person',r.data->>'Relationship' from public.ecd_records r where r.institution_id=i and r.child_id=s and r.kind='pickup' and r.observed_on<=(now() at time zone 'Africa/Accra')::date and nullif(trim(r.data->>'Authorization reference'),'') is not null and public.ecd_child_access(i,s) and public.ecd_role(i) in ('owner','administrator','deputy_owner','category_head','teacher','nanny') $$;
revoke all on function public.ecd_daily_handover(uuid,uuid,text,text,uuid),public.ecd_pickup_options(uuid,uuid) from public,anon;
grant execute on function public.ecd_daily_handover(uuid,uuid,text,text,uuid),public.ecd_pickup_options(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
