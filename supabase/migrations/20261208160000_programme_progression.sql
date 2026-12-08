begin;
create function public.school_change_student_programme(p_school uuid,p_student uuid,p_class uuid,p_year uuid,p_status text,p_reason text,p_programme uuid) returns void language plpgsql security definer set search_path='' as $$ declare d jsonb; n jsonb; c text; begin
if auth.uid() is null or not coalesce(public.is_school_owner(p_school),false) then raise exception 'Owner required'; end if;
if p_status is null or p_status not in ('active','withdrawn','graduated','transferred') or coalesce(trim(p_reason),'')='' then raise exception 'Invalid status or reason'; end if;
select data into d from public.school_records where id=p_student and institution_id=p_school and kind='student' for update;
if not found then raise exception 'Student not found'; end if;
select category into c from public.school_classes where id=p_class and institution_id=p_school;
if not found then raise exception 'Invalid class'; end if;
if p_year is not null and not exists(select 1 from public.school_records where id=p_year and institution_id=p_school and kind='year') then raise exception 'Invalid year'; end if;
n:=d||jsonb_build_object('class',p_class,'category',c,'status',p_status);
if d->>'class' is distinct from p_class::text then n:=n-'section'-'programme'; end if;
if c='shs' then
 if p_programme is not null then
 if not exists(select 1 from public.school_records where id=p_programme and institution_id=p_school and kind='programme' and coalesce(data->>'active','true')='true') then raise exception 'Select an active programme'; end if;
 n:=n||jsonb_build_object('programme',p_programme);
 elsif exists(select 1 from public.school_records where id::text=d->>'programme' and institution_id=p_school and kind='programme') then n:=n||jsonb_build_object('programme',d->>'programme');
 elsif p_status='active' then raise exception 'Select an SHS programme'; end if;
 else n:=n-'programme'; end if;
 if p_year is not null then n:=n||jsonb_build_object('year',p_year); end if;
update public.school_records set data=n where id=p_student;
insert into public.school_student_events(institution_id,student_id,old_data,new_data,reason) values(p_school,p_student,d,n,p_reason);
end $$;
revoke all on function public.school_change_student_programme(uuid,uuid,uuid,uuid,text,text,uuid) from public;
grant execute on function public.school_change_student_programme(uuid,uuid,uuid,uuid,text,text,uuid) to authenticated;

create function public.school_bulk_progression_programme(p_school uuid,p_students uuid[],p_class uuid,p_year uuid,p_status text,p_reason text,p_programme uuid) returns void language plpgsql security invoker set search_path='' as $$
declare s uuid;
begin
if not public.is_school_owner(p_school) then raise exception 'Owner required'; end if;
if coalesce(cardinality(p_students),0) not between 1 and 500 then raise exception 'Select 1 to 500 students'; end if;
for s in select distinct unnest(p_students) order by 1 loop
perform public.school_change_student_programme(p_school,s,p_class,p_year,p_status,p_reason,p_programme);
end loop;
end $$;
revoke all on function public.school_bulk_progression_programme(uuid,uuid[],uuid,uuid,text,text,uuid) from public;
grant execute on function public.school_bulk_progression_programme(uuid,uuid[],uuid,uuid,text,text,uuid) to authenticated;

commit;
