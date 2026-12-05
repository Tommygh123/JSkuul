create table public.school_staff_profiles(institution_id uuid not null,user_id uuid not null,staff_no bigint generated always as identity,photo text check(photo is null or length(photo)<=300000),primary key(institution_id,user_id),foreign key(institution_id,user_id) references public.institution_users(institution_id,user_id) on delete cascade);
alter table public.school_staff_profiles enable row level security;
revoke all on public.school_staff_profiles from anon,authenticated;
create function public.school_staff_profile(i uuid,u uuid,p text default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; begin
if not public.is_school_owner(i) and not (u=auth.uid() and public.is_institution_member(i)) then raise exception 'Not authorized'; end if;
if not exists(select 1 from public.institution_users where institution_id=i and user_id=u) then raise exception 'Staff not found'; end if;
if p is not null and (length(p)>300000 or p !~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$') then raise exception 'Invalid photograph'; end if;
insert into public.school_staff_profiles(institution_id,user_id,photo) values(i,u,p) on conflict(institution_id,user_id) do update set photo=coalesce(excluded.photo,school_staff_profiles.photo);
select jsonb_build_object('number','STF-'||lpad(s.staff_no::text,greatest(5,length(s.staff_no::text)),'0'),'photo',s.photo,'name',coalesce(nullif(pr.display_name,''),a.email)) into result from public.school_staff_profiles s join auth.users a on a.id=s.user_id left join public.profiles pr on pr.id=s.user_id where s.institution_id=i and s.user_id=u; return result; end $$;
revoke all on function public.school_staff_profile(uuid,uuid,text) from public,anon;
grant execute on function public.school_staff_profile(uuid,uuid,text) to authenticated;
