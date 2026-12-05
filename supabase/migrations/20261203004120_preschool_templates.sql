create table if not exists public.ecd_form_templates (
 institution_id uuid not null references public.institutions(id), field text not null, class_name text not null default '', label text not null, active boolean not null default true, primary key(institution_id,field,class_name,label)
);
alter table public.ecd_form_templates enable row level security;
grant select,insert,update on public.ecd_form_templates to authenticated;
create policy ecd_template_read on public.ecd_form_templates for select to authenticated using (public.ecd_role(institution_id) in ('owner','category_head','teacher','nanny','administrator','deputy_owner'));
create policy ecd_template_insert on public.ecd_form_templates for insert to authenticated with check (public.ecd_role(institution_id) in ('owner','category_head','administrator','deputy_owner'));
create policy ecd_template_update on public.ecd_form_templates for update to authenticated using (public.ecd_role(institution_id) in ('owner','category_head','administrator','deputy_owner')) with check (public.ecd_role(institution_id) in ('owner','category_head','administrator','deputy_owner'));
