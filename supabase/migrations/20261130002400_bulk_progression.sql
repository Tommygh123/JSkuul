create function public.school_bulk_progression(p_school uuid,p_students uuid[],p_class uuid,p_year uuid,p_status text,p_reason text) returns void language plpgsql security invoker set search_path='' as $$
declare s uuid;
begin
if not public.is_school_owner(p_school) then raise exception 'Owner required'; end if;
if coalesce(cardinality(p_students),0) not between 1 and 500 then raise exception 'Select 1 to 500 students'; end if;
for s in select distinct unnest(p_students) order by 1 loop
perform public.school_change_student(p_school,s,p_class,p_year,p_status,p_reason);
end loop;
end $$;
revoke all on function public.school_bulk_progression(uuid,uuid[],uuid,uuid,text,text) from public;
grant execute on function public.school_bulk_progression(uuid,uuid[],uuid,uuid,text,text) to authenticated;
