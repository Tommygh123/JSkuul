create function public.school_parent_calendar(s uuid) returns jsonb language sql stable security definer set search_path='' as $$
select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'data',jsonb_build_object('name',r.data->>'name','start',r.data->>'start','end',r.data->>'end','year',r.data->>'year')) order by r.data->>'start'),'[]'::jsonb) from public.school_records r join public.school_records st on st.id=s and st.institution_id=r.institution_id where r.kind in ('year','term') and exists(select 1 from public.school_parent_children() c where c.child_id=s);
$$;
revoke all on function public.school_parent_calendar(uuid) from public,anon;
grant execute on function public.school_parent_calendar(uuid) to authenticated;
