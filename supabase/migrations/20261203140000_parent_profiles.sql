create or replace function public.school_parent_profiles() returns table(child_id uuid,school_name text,child_name text,class_name text,category text,photo text,demo boolean) language sql stable security definer set search_path='' as $$
select c.child_id,c.school_name,c.child_name,c.class_name,c.category,case when s.data->>'photo' ~ '^data:image/(jpeg|png|webp);base64,' then s.data->>'photo' else null end,coalesce(s.data->>'demo_key' like '040P2G-%',false) from public.school_parent_children() c join public.school_records s on s.id=c.child_id and s.kind='student';
$$;
revoke all on function public.school_parent_profiles() from public,anon;
grant execute on function public.school_parent_profiles() to authenticated;
