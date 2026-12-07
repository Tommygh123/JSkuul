begin;
create function public.jskull_owner_profile_on_membership() returns trigger language plpgsql security definer set search_path='' as $$
declare nm text; ph text;
begin
 if not exists(select 1 from public.roles r where r.id=new.role_id and r.institution_id=new.institution_id and r.code='owner') then return new; end if;
 select nullif(trim(raw_user_meta_data->>'full_name'),''),nullif(trim(raw_user_meta_data->>'phone'),'') into nm,ph from auth.users where id=new.user_id;
 if nm is not null then
 insert into public.profiles(id,display_name,phone) values(new.user_id,left(nm,200),left(ph,50)) on conflict(id) do update set display_name=coalesce(nullif(public.profiles.display_name,''),excluded.display_name),phone=coalesce(nullif(public.profiles.phone,''),excluded.phone);
 new.school_display_name:=coalesce(nullif(new.school_display_name,''),left(nm,200));
 end if;
 return new;
end $$;
revoke all on function public.jskull_owner_profile_on_membership() from public,anon,authenticated;
create trigger jskull_owner_profile_on_membership before insert on public.institution_users for each row execute function public.jskull_owner_profile_on_membership();
commit;
