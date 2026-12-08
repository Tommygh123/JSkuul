begin;
create function public.school_seed_shs_programmes(p_school uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||':programmes',0));
 insert into public.school_records(institution_id,kind,data)
 select p_school,'programme',jsonb_build_object('name',v.name,'code',v.code,'category','shs','active',false)
 from (values ('SCI','General Science'),('ART','General Arts'),('BUS','Business'),('AGR','Agricultural Science'),('HE','Home Economics'),('VA','Visual Arts'),('TECH','Technical')) v(code,name)
 where not exists(select 1 from public.school_records r where r.institution_id=p_school and r.kind='programme' and (lower(trim(r.data->>'name'))=lower(v.name) or upper(r.data->>'code')=v.code));
end $$;
create function public.school_seed_shs_trigger() returns trigger language plpgsql security definer set search_path='' as $$ begin if new.category='shs' then perform public.school_seed_shs_programmes(new.institution_id); end if; return new; end $$;
create trigger school_seed_shs after insert on public.school_categories for each row execute function public.school_seed_shs_trigger();
do $$ declare s record; begin for s in select institution_id from public.school_categories where category='shs' loop perform public.school_seed_shs_programmes(s.institution_id); end loop; end $$;
create function public.school_save_programme(p_school uuid,p_id uuid,p_name text,p_active boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; d jsonb; c text; n text:=trim(coalesce(p_name,''));
begin
 if auth.uid() is null or not coalesce(public.is_school_owner(p_school),false) then raise exception 'Access denied'; end if;
 if not exists(select 1 from public.school_categories where institution_id=p_school and category='shs') then raise exception 'SHS not enabled'; end if;
 if length(n) not between 1 and 120 or p_active is null then raise exception 'Valid programme name and status required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||':programmes',0));
 if exists(select 1 from public.school_records where institution_id=p_school and kind='programme' and lower(trim(data->>'name'))=lower(n) and id is distinct from p_id) then raise exception 'Programme name already exists'; end if;
 if p_id is not null then select data into d from public.school_records where id=p_id and institution_id=p_school and kind='programme' for update; if not found then raise exception 'Programme not found'; end if; end if;
 c:=coalesce(nullif(d->>'code',''),'PRG-'||upper(replace(gen_random_uuid()::text,'-','')));
 d:=coalesce(d,'{}'::jsonb)||jsonb_build_object('name',n,'code',c,'category','shs','active',p_active);
 if p_id is null then insert into public.school_records(institution_id,kind,data) values(p_school,'programme',d) returning id into result; else update public.school_records set data=d where id=p_id and institution_id=p_school and kind='programme' returning id into result; end if;
 return result;
end $$;
revoke all on function public.school_seed_shs_programmes(uuid),public.school_seed_shs_trigger(),public.school_save_programme(uuid,uuid,text,boolean) from public,anon,authenticated;
grant execute on function public.school_save_programme(uuid,uuid,text,boolean) to authenticated;
commit;
