create table public.school_attendance (
 institution_id uuid not null references public.institutions(id),
 student_id uuid not null references public.school_records(id),
 class_id uuid not null references public.school_classes(id),
 session_date date not null,
 attendance_status text not null check(attendance_status in ('present','late','absent','excused')),
 remarks text not null default '',
 primary key(institution_id,student_id,session_date)
);
alter table public.school_attendance enable row level security;
revoke all on public.school_attendance from anon, authenticated;
grant select,insert,update on public.school_attendance to authenticated;
create policy owner_attendance on public.school_attendance for all to authenticated using(public.is_school_owner(institution_id)) with check(public.is_school_owner(institution_id));
create function public.school_validate_attendance() returns trigger language plpgsql set search_path='' as $$
begin
 if not exists(select 1 from public.school_records r where r.id=new.student_id and r.institution_id=new.institution_id and r.kind='student' and r.data->>'class'=new.class_id::text) or not exists(select 1 from public.school_classes c where c.id=new.class_id and c.institution_id=new.institution_id) then raise exception 'Student and class must belong to this school and match enrollment'; end if;
 return new;
end $$;
create trigger school_attendance_validate before insert or update on public.school_attendance for each row execute function public.school_validate_attendance();
