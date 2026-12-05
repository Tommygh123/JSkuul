-- Keep existing assignment foreign keys and link academic records to staff accounts.
create unique index school_teacher_user_unique on public.school_records(institution_id,(data->>'user_id')) where kind='teacher' and data ? 'user_id';
create function public.school_sync_teachers(i uuid) returns table(id uuid,name text,categories text[]) language plpgsql security definer set search_path='' as $$ begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
insert into public.school_records(institution_id,kind,data)
select i,'teacher',jsonb_build_object('user_id',u.user_id,'name',u.display_name,'email',u.email) from public.school_user_directory(i) u where u.role='teacher' and u.status='active'
on conflict (institution_id,(data->>'user_id')) where kind='teacher' and data ? 'user_id' do update set data=public.school_records.data || excluded.data;
return query select t.id,u.display_name,u.categories from public.school_records t join public.school_user_directory(i) u on t.data->>'user_id'=u.user_id::text where t.institution_id=i and t.kind='teacher' and u.role='teacher' and u.status='active';
end $$;
revoke all on function public.school_sync_teachers(uuid) from public,anon;
grant execute on function public.school_sync_teachers(uuid) to authenticated;
create function public.school_check_staff_assignment() returns trigger language plpgsql security definer set search_path='' as $$ begin
if not exists(select 1 from public.school_records t join public.institution_users u on u.institution_id=t.institution_id and u.user_id::text=t.data->>'user_id' join public.roles r on r.id=u.role_id and r.institution_id=u.institution_id join public.school_classes c on c.id=new.class_id and c.institution_id=u.institution_id join public.school_user_categories a on a.institution_id=u.institution_id and a.user_id=u.user_id and a.category=c.category where t.id=new.teacher_id and t.institution_id=new.institution_id and t.kind='teacher' and u.status='active' and r.code='teacher' and r.is_active) then raise exception 'Select an active teacher authorized for this category'; end if; return new; end $$;
create trigger check_staff_assignment before insert or update on public.school_teaching_assignments for each row execute function public.school_check_staff_assignment();
