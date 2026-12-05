create function public.ecd_gallery_manage(p uuid, action text, heading text, feedback text) returns void language plpgsql security definer set search_path='' as $$
begin
if action not in ('edit','remove') or action is null then raise exception 'Invalid action'; end if;
if action='edit' and (nullif(trim(heading),'') is null or nullif(trim(feedback),'') is null) then raise exception 'Title and feedback required'; end if;
update public.ecd_gallery g set title=case when action='edit' then trim(heading) else g.title end, notes=case when action='edit' then trim(feedback) else g.notes end,status=case when action='remove' then 'withdrawn' else g.status end where g.id=p and g.status='draft' and g.author=auth.uid() and public.ecd_child_access(g.institution_id,g.child_id) and public.ecd_role(g.institution_id) in ('owner','administrator','deputy_owner','category_head','teacher');
if not found then raise exception 'Only your pending evidence may be edited or removed'; end if;
end $$;
revoke all on function public.ecd_gallery_manage(uuid,text,text,text) from public,anon;
grant execute on function public.ecd_gallery_manage(uuid,text,text,text) to authenticated;
create function public.ecd_gallery_date_guard() returns trigger language plpgsql set search_path='' as $$ begin if new.observed_on > (now() at time zone 'Africa/Accra')::date then raise exception 'Evidence date cannot be in the future'; end if; return new; end $$;
create trigger ecd_gallery_date_guard before insert or update of observed_on on public.ecd_gallery for each row execute function public.ecd_gallery_date_guard();
create function public.ecd_gallery_no_republish() returns trigger language plpgsql set search_path='' as $$ begin if old.status='withdrawn' and new.status='published' then raise exception 'Withdrawn evidence must be submitted as a new record'; end if; return new; end $$;
create trigger ecd_gallery_no_republish before update of status on public.ecd_gallery for each row execute function public.ecd_gallery_no_republish();
