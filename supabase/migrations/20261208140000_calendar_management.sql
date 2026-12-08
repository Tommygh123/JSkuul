-- Conservative calendar management: never remove referenced periods.
create function public.school_remove_calendar_periods(p_school uuid,p_category text,p_year uuid,p_ids uuid[]) returns void language plpgsql security definer set search_path='' as $$
declare r record; t record; c record; used boolean; begin
if not public.is_school_owner(p_school) then raise exception 'Owner access required'; end if;
if not exists(select 1 from public.school_categories where institution_id=p_school and category=p_category) or not exists(select 1 from public.school_records where institution_id=p_school and kind='year' and id=p_year) then raise exception 'Invalid category or year'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text,0));
-- Lock public data tables to prevent concurrent reference creation during the check.
for t in select schemaname,tablename from pg_catalog.pg_tables where schemaname='public' order by tablename loop
 execute format('lock table %I.%I in share row exclusive mode',t.schemaname,t.tablename);
end loop;
if coalesce(cardinality(p_ids),0)=0 then raise exception 'Select periods'; end if;
if exists(select 1 from unnest(p_ids) x where not exists(select 1 from public.school_records s where s.id=x and s.institution_id=p_school and s.kind='term' and s.data->>'year'=p_year::text and (s.data->>'category' is null or s.data->>'category'=p_category))) then raise exception 'Invalid period selection'; end if;
for r in select * from public.school_records where id=any(p_ids) loop
 for t in select schemaname,tablename from pg_catalog.pg_tables where schemaname='public' loop
  if t.tablename='school_records' then
   select exists(select 1 from public.school_records s where s.id<>r.id and strpos(s.data::text,r.id::text)>0) into used;
  else
   execute format('select exists(select 1 from %I.%I x where strpos(to_jsonb(x)::text,$1)>0)',t.schemaname,t.tablename) into used using r.id::text;
  end if;
  if used then raise exception 'Period % is referenced by existing records (%). No changes made.',r.data->>'name',t.tablename; end if;
 end loop;
 -- Legacy text-based period references cannot be reliably mapped: refuse if present.
 if exists(select 1 from public.fin_invoices where institution_id=p_school and period not like 'term:%') then raise exception 'Legacy invoices require review before removing periods'; end if;
 if r.data->>'category' is null then
  for c in select category from public.school_categories where institution_id=p_school and category<>p_category loop
   if exists(select 1 from public.school_records s where s.institution_id=p_school and s.kind='term' and s.data->>'year'=p_year::text and s.data->>'category'=c.category and (s.data->>'start')::date<=(r.data->>'end')::date and (s.data->>'end')::date>=(r.data->>'start')::date) then raise exception 'Existing category calendar overlaps; review first'; end if;
   insert into public.school_records(institution_id,kind,data) values(p_school,'term',r.data||jsonb_build_object('category',c.category));
  end loop;
 end if;
 delete from public.school_records where id=r.id;
end loop;
end $$;

revoke all on function public.school_remove_calendar_periods(uuid,text,uuid,uuid[]) from public;
grant execute on function public.school_remove_calendar_periods(uuid,text,uuid,uuid[]) to authenticated;
