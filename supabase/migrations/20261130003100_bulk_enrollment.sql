create function public.school_bulk_enroll(i uuid,entries jsonb) returns text[] language plpgsql security definer set search_path='' as $$
declare e jsonb; result text[]:='{}'; begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
if jsonb_typeof(entries)<>'array' or jsonb_array_length(entries) not between 1 and 500 then raise exception 'Import 1 to 500 students'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(i::text,29));
for e in select value from jsonb_array_elements(entries) loop
if exists(select 1 from public.school_records where institution_id=i and kind='student' and lower(trim(data->>'name'))=lower(trim(e->'student'->>'name')) and coalesce(data->>'birth_date','')=coalesce(e->'student'->>'birth_date','') and data->>'class'=e->'student'->>'class') then raise exception 'Possible duplicate student: %',e->'student'->>'name'; end if;
result:=array_append(result,public.school_enroll(i,e->'student',e->'guardian',null)); end loop; return result; end $$;
revoke all on function public.school_bulk_enroll(uuid,jsonb) from public,anon;
grant execute on function public.school_bulk_enroll(uuid,jsonb) to authenticated;
alter table public.school_invitations add column photo text check(photo is null or (length(photo)<=300000 and photo ~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$'));
create function public.school_invite_photo(i uuid,k uuid,p text) returns void language plpgsql security definer set search_path='' as $$ begin
if not public.is_school_owner(i) then raise exception 'Owner required'; end if;
update public.school_invitations set photo=p where institution_id=i and id=k and status='pending'; if not found then raise exception 'Pending invitation not found'; end if; end $$;
revoke all on function public.school_invite_photo(uuid,uuid,text) from public,anon;
grant execute on function public.school_invite_photo(uuid,uuid,text) to authenticated;
create function public.school_apply_invite_photo() returns trigger language plpgsql security definer set search_path='' as $$ begin
if new.status='accepted' and old.status='pending' and new.photo is not null then
insert into public.school_staff_profiles(institution_id,user_id,photo) values(new.institution_id,auth.uid(),new.photo) on conflict(institution_id,user_id) do update set photo=excluded.photo;
new.photo:=null; end if; return new; end $$;
create trigger school_apply_invite_photo before update of status on public.school_invitations for each row execute function public.school_apply_invite_photo();
