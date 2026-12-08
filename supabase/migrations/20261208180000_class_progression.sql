begin;
create function public.school_progress_class(p_school uuid,p_source uuid,p_from uuid,p_to uuid,p_target uuid,p_repeat uuid[],p_programme uuid,p_expected uuid[]) returns void language plpgsql security definer set search_path='' as $$
declare s uuid; actual uuid[]; a date; b date; begin
if auth.uid() is null or not coalesce(public.is_school_owner(p_school),false) then raise exception 'Owner required'; end if;
select (data->>'end')::date into a from public.school_records where institution_id=p_school and kind='year' and id=p_from;
select (data->>'start')::date into b from public.school_records where institution_id=p_school and kind='year' and id=p_to;
if a is null or b is null or b<=a or p_source=p_target then raise exception 'Invalid progression years or destination'; end if;
if (select count(*) from public.school_classes where institution_id=p_school and id in (p_source,p_target))<>2 then raise exception 'Invalid classes'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text,0));
select array_agg(id order by id) into actual from (select id from public.school_records where institution_id=p_school and kind='student' and data->>'class'=p_source::text and data->>'year'=p_from::text and coalesce(data->>'status','active')='active' order by id for update) q;
if actual is null or actual is distinct from (select array_agg(distinct x order by x) from unnest(p_expected) x) then raise exception 'Class changed; refresh and review'; end if;
if not coalesce(p_repeat,'{}'::uuid[]) <@ actual then raise exception 'Invalid repeat selection'; end if;
foreach s in array actual loop
if s=any(coalesce(p_repeat,'{}'::uuid[])) then perform public.school_change_student_programme(p_school,s,p_source,p_to,'active','Annual progression: repeat',null);
else perform public.school_change_student_programme(p_school,s,p_target,p_to,'active','Annual progression: promote',p_programme); end if;
end loop;
end $$;
create function public.school_repeat_promoted(p_school uuid,p_student uuid,p_source uuid,p_target uuid,p_year uuid) returns void language plpgsql security definer set search_path='' as $$
declare ev public.school_student_events%rowtype; d jsonb; n jsonb; begin
if auth.uid() is null or not coalesce(public.is_school_owner(p_school),false) then raise exception 'Owner required'; end if;
select data into d from public.school_records where id=p_student and institution_id=p_school and kind='student' for update;
select * into ev from public.school_student_events where institution_id=p_school and student_id=p_student order by created_at desc,id desc limit 1;
if ev.id is null or ev.reason<>'Annual progression: promote' or ev.old_data->>'class' is distinct from p_source::text or ev.new_data->>'class' is distinct from p_target::text or ev.new_data->>'year' is distinct from p_year::text or d is distinct from ev.new_data then raise exception 'Student has changed; use lifecycle review'; end if;
-- Restore class placement only; keep the new academic year and other profile data.
n:=(d-'section'-'programme')||jsonb_build_object('class',ev.old_data->>'class','category',ev.old_data->>'category');
if ev.old_data ? 'section' then n:=n||jsonb_build_object('section',ev.old_data->'section'); end if;
if ev.old_data ? 'programme' then n:=n||jsonb_build_object('programme',ev.old_data->'programme'); end if;
update public.school_records set data=n where id=p_student and institution_id=p_school;
insert into public.school_student_events(institution_id,student_id,old_data,new_data,reason) values(p_school,p_student,d,n,'Annual progression: repeat after promotion');
end $$;
revoke all on function public.school_progress_class(uuid,uuid,uuid,uuid,uuid,uuid[],uuid,uuid[]) from public;
revoke all on function public.school_repeat_promoted(uuid,uuid,uuid,uuid,uuid) from public;
grant execute on function public.school_progress_class(uuid,uuid,uuid,uuid,uuid,uuid[],uuid,uuid[]) to authenticated;
grant execute on function public.school_repeat_promoted(uuid,uuid,uuid,uuid,uuid) to authenticated;
commit;
