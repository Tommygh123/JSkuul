create function public.school_parent_children() returns table(child_id uuid,school_name text,child_name text,class_name text,category text) language sql stable security definer set search_path='' as $$
select distinct s.id,i.name,s.data->>'name',c.name,c.category from public.ecd_parent_access a join auth.users u on u.id=auth.uid() and u.email_confirmed_at is not null and lower(u.email)=a.email join public.school_records g on g.id=a.guardian_id and g.institution_id=a.institution_id and g.kind='guardian' and lower(trim(g.data->>'email'))=a.email join public.school_guardian_links l on l.guardian_id=g.id and l.institution_id=a.institution_id and l.status='active' join public.school_records s on s.id=l.student_id and s.institution_id=a.institution_id and s.kind='student' join public.school_classes c on c.id::text=s.data->>'class' and c.institution_id=a.institution_id join public.institutions i on i.id=a.institution_id and i.status='active' where a.enabled and coalesce(s.data->>'status','active')='active' $$;

create function public.school_parent_academic(s uuid) returns jsonb language sql stable security definer set search_path='' as $$
select jsonb_build_object('attendance',coalesce((select jsonb_agg(jsonb_build_object('date',a.session_date,'status',a.attendance_status) order by a.session_date desc) from public.school_attendance a where a.student_id=s and a.institution_id=st.institution_id),'[]'::jsonb),'results',coalesce((select jsonb_agg(jsonb_build_object('subject',la.name,'term',tr.data->>'name','year',yr.data->>'name','ca',j->'ca','exam',j->'exam','total',j->'total')) from public.school_result_batches b join public.school_teaching_assignments t on t.id=b.assignment_id and t.institution_id=st.institution_id join public.school_learning_areas la on la.id=t.subject_id and la.institution_id=st.institution_id join public.school_records tr on tr.id=t.term_id and tr.institution_id=st.institution_id left join public.school_records yr on yr.id::text=tr.data->>'year' and yr.institution_id=st.institution_id cross join lateral jsonb_array_elements(b.snapshot->'students') j where b.status='published' and j->>'student_id'=s::text),'[]'::jsonb)) from public.school_records st where st.id=s and exists(select 1 from public.school_parent_children() c where c.child_id=s and c.category<>'preschool') $$;
revoke all on function public.school_parent_children(),public.school_parent_academic(uuid) from public,anon;
grant execute on function public.school_parent_children(),public.school_parent_academic(uuid) to authenticated;
-- Owner-triggered fictional records, never run automatically on migration.
create function public.school_parent_demo(i uuid,y uuid,t uuid) returns integer language plpgsql security definer set search_path='' as $$
declare c record; n int; sid uuid; gid uuid; family int; m int; d date; total int:=0; em text; begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
if not exists(select 1 from public.school_records where id=y and institution_id=i and kind='year') or not exists(select 1 from public.school_records where id=t and institution_id=i and kind='term' and data->>'year'=y::text) then raise exception 'Invalid year or term'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(i::text,4050));
for c in select * from public.school_classes where institution_id=i and name in ('Crèche','Nursery','KG1','KG2','Basic 4','JHS 2','SHS 1') loop
for n in 1..2 loop
family:=n; em:='jskull-demo-'||family||'-'||left(i::text,8)||'@example.test';
select id into gid from public.school_records where institution_id=i and kind='guardian' and data->>'demo_key'='040P2G-family-'||family;
if gid is null then insert into public.school_records(institution_id,kind,data) values(i,'guardian',jsonb_build_object('name','DEMO Parent '||family,'email',em,'demo_key','040P2G-family-'||family)) returning id into gid; end if;
select id into sid from public.school_records where institution_id=i and kind='student' and data->>'demo_key'='040P2G-'||c.id||'-'||n;
if sid is not null then continue; end if;
insert into public.school_records(institution_id,kind,data) values(i,'student',jsonb_build_object('name','DEMO '||c.name||' Child '||n,'number','DEMO-G-'||left(c.id::text,8)||'-'||n,'class',c.id,'category',c.category,'year',y,'term',t,'admission_year',y,'admission_term',t,'status','active','demo_key','040P2G-'||c.id||'-'||n)) returning id into sid;
insert into public.school_guardian_links(institution_id,guardian_id,student_id,relationship) values(i,gid,sid,'guardian');
for m in 0..2 loop
d:=(date_trunc('month',current_date)-make_interval(months=>m))::date;
if c.category='preschool' then
insert into public.ecd_records(institution_id,child_id,kind,observed_on,data,author,report_status) values(i,sid,'care',d,jsonb_build_object('Attendance','Present','Arrival time','07:45','Meals / water','Ate well','Rest / toileting / hygiene','Rested well','Mood / wellbeing','Settled'),auth.uid(),'draft'),(i,sid,'report',d,jsonb_build_object('Communication & language',case m when 2 then 'E' when 1 then 'D' else 'C' end,'Physical development','D','Personal, social & emotional','D','Cognitive development','D','Early numeracy & thinking','E','Creativity & expression','C','Self-care & independence','D'),auth.uid(),'published');
else insert into public.school_attendance(institution_id,student_id,class_id,session_date,attendance_status) values(i,sid,c.id,d,'present'); end if;
end loop; total:=total+1;
end loop; end loop; return total; end $$;
revoke all on function public.school_parent_demo(uuid,uuid,uuid) from public,anon;
grant execute on function public.school_parent_demo(uuid,uuid,uuid) to authenticated;
