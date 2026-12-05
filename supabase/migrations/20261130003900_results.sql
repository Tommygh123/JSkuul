create table public.school_result_batches(assignment_id uuid primary key references public.school_teaching_assignments(id), status text not null check(status in ('submitted','approved','published','returned')), snapshot jsonb not null, updated_at timestamptz not null default now());
alter table public.school_result_batches enable row level security;
create policy result_read on public.school_result_batches for select to authenticated using(public.school_can_assess(assignment_id));
revoke all on public.school_result_batches from anon,authenticated;
grant select on public.school_result_batches to authenticated;
create function public.school_result_action(a uuid, action text, ca numeric default 40) returns void language plpgsql security definer set search_path='' as $$
declare t public.school_teaching_assignments%rowtype; b public.school_result_batches%rowtype; snap jsonb; begin
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(a::text,0));
select * into t from public.school_teaching_assignments where id=a;
if not found or not public.school_can_assess(a) or t.subject_id is null then raise exception 'Unauthorized subject'; end if;
select * into b from public.school_result_batches where assignment_id=a;
if action='submit' then
if b.status is not null and b.status<>'returned' then raise exception 'Already submitted'; end if;
if ca is null or ca<=0 or ca>=100 then raise exception 'Invalid CA weight'; end if;
if not exists(select 1 from public.school_assessments where assignment_id=a and kind='exam') or not exists(select 1 from public.school_assessments where assignment_id=a and kind<>'exam') then raise exception 'CA and examination required'; end if;
with roster as (select s.id,s.data from public.school_records s join public.school_records tr on tr.id=t.term_id where s.institution_id=t.institution_id and s.kind='student' and s.data->>'class'=t.class_id::text and s.data->>'year'=tr.data->>'year' and (t.section_id is null or s.data->>'section'=t.section_id::text) and coalesce(s.data->>'status','active')='active'), totals as (select r.id,r.data, count(sc.score)=count(*) complete, sum(sc.score) filter(where x.kind<>'exam')/sum(x.maximum) filter(where x.kind<>'exam')*ca cw,sum(sc.score) filter(where x.kind='exam')/sum(x.maximum) filter(where x.kind='exam')*(100-ca) ew from roster r cross join public.school_assessments x left join public.school_assessment_scores sc on sc.assessment_id=x.id and sc.student_id=r.id where x.assignment_id=a group by r.id,r.data) select jsonb_agg(jsonb_build_object('student_id',id,'name',data->>'name','number',data->>'number','complete',complete,'ca',round(cw,2),'exam',round(ew,2),'total',round(cw+ew,2))) into snap from totals;
if snap is null or exists(select 1 from jsonb_array_elements(snap) j where not (j->>'complete')::boolean) then raise exception 'All students must have all scores'; end if;
insert into public.school_result_batches values(a,'submitted',jsonb_build_object('ca_weight',ca,'students',snap),now()) on conflict(assignment_id) do update set status='submitted',snapshot=excluded.snapshot,updated_at=now();
else
if not public.is_school_owner(t.institution_id) then raise exception 'Owner required'; end if;
if not ((action='approved' and b.status='submitted') or (action='published' and b.status='approved') or (action='returned' and b.status in ('submitted','approved'))) then raise exception 'Invalid transition'; end if;
update public.school_result_batches set status=action,updated_at=now() where assignment_id=a;
end if; end $$;
revoke all on function public.school_result_action(uuid,text,numeric) from public,anon;
grant execute on function public.school_result_action(uuid,text,numeric) to authenticated;
create function public.school_lock_result_scores() returns trigger language plpgsql security definer set search_path='' as $$ declare a uuid; begin if TG_TABLE_NAME='school_assessments' then a:=new.assignment_id; else select assignment_id into a from public.school_assessments where id=new.assessment_id; end if; perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(a::text,0)); if exists(select 1 from public.school_result_batches where assignment_id=a and status<>'returned') then raise exception 'Results locked'; end if; return new; end $$;
create trigger lock_result_assessment before insert on public.school_assessments for each row execute function public.school_lock_result_scores();
create trigger lock_result_score before insert or update on public.school_assessment_scores for each row execute function public.school_lock_result_scores();
