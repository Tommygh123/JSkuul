create or replace function public.school_prepare_next_year(p_school uuid,p_from uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare src jsonb; nm text; y uuid; ys date; ye date; c text; periods jsonb; begin
if auth.uid() is null or not coalesce(public.is_school_owner(p_school),false) then raise exception 'Owner required'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text,0));
select data into src from public.school_records where institution_id=p_school and kind='year' and id=p_from;
if src is null or coalesce(src->>'name','') !~ '^[0-9]{4}/[0-9]{4}$' then raise exception 'Select a valid academic year'; end if;
nm:=split_part(src->>'name','/',2)||'/'||(split_part(src->>'name','/',2)::int+1)::text;
ys:=((src->>'start')::date+interval '1 year')::date; ye:=((src->>'end')::date+interval '1 year')::date;
select id into y from public.school_records where institution_id=p_school and kind='year' and data->>'name'=nm;
if y is null then
if ys<=(src->>'end')::date or exists(select 1 from public.school_records where institution_id=p_school and kind='year' and (data->>'start')::date<=ye and (data->>'end')::date>=ys) then raise exception 'Academic years overlap; review Settings'; end if;
insert into public.school_records(institution_id,kind,data) values(p_school,'year',jsonb_build_object('name',nm,'start',ys,'end',ye)) returning id into y;
end if;
for c in select category from public.school_categories where institution_id=p_school loop
if not exists(select 1 from public.school_records where institution_id=p_school and kind='term' and data->>'year'=y::text and (data->>'category' is null or data->>'category'=c)) then
select jsonb_agg(jsonb_build_object('name',data->>'name','start',((data->>'start')::date+interval '1 year')::date,'end',((data->>'end')::date+interval '1 year')::date) order by data->>'start') into periods from public.school_records where institution_id=p_school and kind='term' and data->>'year'=p_from::text and (data->>'category'=c or (data->>'category' is null and not exists(select 1 from public.school_records r where r.institution_id=p_school and r.kind='term' and r.data->>'year'=p_from::text and r.data->>'category'=c)));
if periods is not null then perform public.school_generate_category_calendar(p_school,nm,c,periods); end if;
end if;
end loop;
return y; end $$;
revoke all on function public.school_prepare_next_year(uuid,uuid) from public;
grant execute on function public.school_prepare_next_year(uuid,uuid) to authenticated;
