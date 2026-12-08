create or replace function public.fin_class_bill(p_school uuid,p_classes uuid[],p_year uuid,p_term uuid,p_preview boolean default true) returns jsonb language plpgsql security definer set search_path='' as $$
declare y jsonb; t jsonb; n integer; total numeric; k text; begin
if not public.is_school_owner(p_school) then raise exception 'Owner access required'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text,0));
select data into y from public.school_records where id=p_year and institution_id=p_school and kind='year';
select data into t from public.school_records where id=p_term and institution_id=p_school and kind='term' and data->>'year'=p_year::text;
if y is null or t is null or coalesce(cardinality(p_classes),0)=0 then raise exception 'Select valid year, term and classes'; end if;
if exists(select 1 from unnest(p_classes) c where not exists(select 1 from public.school_classes where id=c and institution_id=p_school)) then raise exception 'Invalid class'; end if;
if t->>'category' is not null and exists(select 1 from public.school_classes where institution_id=p_school and id=any(p_classes) and category<>t->>'category') then raise exception 'Academic period does not belong to selected classes'; end if;
k:='term:'||p_term::text;
-- Legacy free-text invoices must be reviewed before automated billing.
if exists(select 1 from public.fin_invoices i join public.school_records s on s.id=i.student_id where i.institution_id=p_school and s.data->>'class' in (select unnest(p_classes)::text) and i.period not like 'term:%') then raise exception 'Legacy invoices exist for selected classes; reconcile billing periods before bulk billing'; end if;
with candidates as (select s.id student_id,f.id fee_id,c.category,s.data->>'name' student_name,f.data->>'name' description,(f.data->>'amount')::numeric amount from public.school_records s join public.school_classes c on c.id::text=s.data->>'class' and c.institution_id=p_school join public.school_records f on f.institution_id=p_school and f.kind='fee' and f.data->>'class'=c.id::text where s.institution_id=p_school and s.kind='student' and c.id=any(p_classes) and s.data->>'year'=p_year::text and coalesce(s.data->>'status','active')='active' and f.data->>'year'=p_year::text and (coalesce(f.data->>'term','')='' or f.data->>'term'=p_term::text) and coalesce((f.data->>'active')::boolean,true) and coalesce((f.data->>'compulsory')::boolean,true) and f.data->>'frequency'='termly' and not exists(select 1 from public.fin_invoices i where i.institution_id=p_school and i.student_id=s.id and i.fee_id=f.id and i.period=k)), inserted as (insert into public.fin_invoices(institution_id,student_id,fee_id,category,student_name,description,period,amount) select p_school,student_id,fee_id,category,student_name,description,k,amount from candidates where not p_preview on conflict(institution_id,student_id,fee_id,period) do nothing returning amount) select count(*),coalesce(sum(amount),0) into n,total from (select amount from candidates where p_preview union all select amount from inserted) q;
return jsonb_build_object('lines',n,'total',total); end $$;
revoke all on function public.fin_class_bill(uuid,uuid[],uuid,uuid,boolean) from public;
grant execute on function public.fin_class_bill(uuid,uuid[],uuid,uuid,boolean) to authenticated;
create or replace function public.fin_save_fee_structure(p_school uuid,p_classes uuid[],p_year uuid,p_term uuid,p_items jsonb,p_edit uuid default null) returns void language plpgsql security definer set search_path='' as $$
declare c uuid; item jsonb; cat text; d jsonb; n numeric; begin
if not public.is_school_owner(p_school) then raise exception 'Owner access required'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text,0));
if coalesce(cardinality(p_classes),0)=0 or jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items)=0 then raise exception 'Select classes and fees'; end if;
if not exists(select 1 from public.school_records where id=p_year and institution_id=p_school and kind='year') then raise exception 'Invalid academic year'; end if;
if p_term is not null and not exists(select 1 from public.school_records where id=p_term and institution_id=p_school and kind='term' and data->>'year'=p_year::text) then raise exception 'Invalid term'; end if;
if p_edit is not null and (cardinality(p_classes)<>1 or jsonb_array_length(p_items)<>1) then raise exception 'Edit one fee at a time'; end if;
foreach c in array p_classes loop
select category into cat from public.school_classes where id=c and institution_id=p_school;
if not found then raise exception 'Invalid class'; end if;
if p_term is not null and exists(select 1 from public.school_records where id=p_term and data->>'category' is not null and data->>'category'<>cat) then raise exception 'Academic period does not belong to class'; end if;
for item in select value from jsonb_array_elements(p_items) loop
n:=(item->>'amount')::numeric;
if coalesce(trim(item->>'name'),'')='' or n is null or n<=0 or n>999999999999.99 or n<>round(n,2) or coalesce(item->>'frequency','') not in ('once','daily','weekly','monthly','termly','annual') then raise exception 'Invalid fee details'; end if;
if exists(select 1 from public.school_records r where r.institution_id=p_school and r.kind='fee' and r.id is distinct from p_edit and r.data->>'class'=c::text and lower(trim(r.data->>'name'))=lower(trim(item->>'name')) and coalesce(r.data->>'year',p_year::text)=p_year::text and (coalesce(r.data->>'term','')='' or p_term is null or r.data->>'term'=p_term::text)) then raise exception 'Overlapping fee already exists: %',item->>'name'; end if;
d:=jsonb_build_object('name',trim(item->>'name'),'amount',n,'frequency',item->>'frequency','class',c,'category',cat,'year',p_year,'term',p_term,'compulsory',coalesce((item->>'compulsory')::boolean,true),'instalments',coalesce((item->>'instalments')::boolean,true),'active',true);
if p_edit is null then insert into public.school_records(institution_id,kind,data) values(p_school,'fee',d); else update public.school_records set data=d||jsonb_build_object('active',coalesce((data->>'active')::boolean,true)) where id=p_edit and institution_id=p_school and kind='fee' and data->>'class'=c::text; if not found then raise exception 'Fee not found'; end if; end if;
end loop; end loop; end $$;
revoke all on function public.fin_save_fee_structure(uuid,uuid[],uuid,uuid,jsonb,uuid) from public;
grant execute on function public.fin_save_fee_structure(uuid,uuid[],uuid,uuid,jsonb,uuid) to authenticated;

create function public.school_generate_category_calendar(p_school uuid,p_name text,p_category text,p_periods jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare y uuid; a date; b date; prev date; item jsonb; ys date; ye date; begin
if not public.is_school_owner(p_school) then raise exception 'Owner access required'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text,0));
if p_name !~ '^[0-9]{4}/[0-9]{4}$' or split_part(p_name,'/',2)::int<>split_part(p_name,'/',1)::int+1 or not exists(select 1 from public.school_categories where institution_id=p_school and category=p_category) then raise exception 'Invalid year or category'; end if;
if jsonb_typeof(p_periods) is distinct from 'array' or jsonb_array_length(p_periods) not between 1 and 12 then raise exception 'Invalid periods'; end if;
select id,(data->>'start')::date,(data->>'end')::date into y,ys,ye from public.school_records where institution_id=p_school and kind='year' and data->>'name'=p_name;
if y is null then ys:=make_date(split_part(p_name,'/',1)::int,8,1); ye:=make_date(split_part(p_name,'/',2)::int,7,31); if exists(select 1 from public.school_records where institution_id=p_school and kind='year' and (data->>'start')::date<=ye and (data->>'end')::date>=ys) then raise exception 'Academic years overlap'; end if; insert into public.school_records(institution_id,kind,data) values(p_school,'year',jsonb_build_object('name',p_name,'start',ys,'end',ye)) returning id into y; end if;
if exists(select 1 from public.school_records where institution_id=p_school and kind='term' and data->>'year'=y::text and (data->>'category' is null or data->>'category'=p_category)) then raise exception 'Calendar already exists, including any shared legacy periods. Existing periods retained.'; end if;
for item in select value from jsonb_array_elements(p_periods) loop a:=(item->>'start')::date; b:=(item->>'end')::date; if a is null or b is null or a>b or a<ys or b>ye or (prev is not null and a<=prev) or coalesce(trim(item->>'name'),'')='' then raise exception 'Invalid or overlapping period dates'; end if; prev:=b; insert into public.school_records(institution_id,kind,data) values(p_school,'term',jsonb_build_object('name',item->>'name','year',y,'category',p_category,'start',a,'end',b)); end loop; return y; end $$;
revoke all on function public.school_generate_category_calendar(uuid,text,text,jsonb) from public;
grant execute on function public.school_generate_category_calendar(uuid,text,text,jsonb) to authenticated;
revoke execute on function public.school_generate_calendar(uuid,text,jsonb) from authenticated;
