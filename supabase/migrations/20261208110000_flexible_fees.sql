create function public.fin_save_fee_structure(p_school uuid,p_classes uuid[],p_year uuid,p_term uuid,p_items jsonb,p_edit uuid default null) returns void language plpgsql security definer set search_path='' as $$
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
for item in select value from jsonb_array_elements(p_items) loop
n:=(item->>'amount')::numeric;
if coalesce(trim(item->>'name'),'')='' or n is null or n<=0 or n>999999999999.99 or n<>round(n,2) or coalesce(item->>'frequency','') not in ('once','daily','weekly','monthly','termly','annual') then raise exception 'Invalid fee details'; end if;
if exists(select 1 from public.school_records r where r.institution_id=p_school and r.kind='fee' and r.id is distinct from p_edit and r.data->>'class'=c::text and lower(trim(r.data->>'name'))=lower(trim(item->>'name')) and coalesce(r.data->>'year',p_year::text)=p_year::text and (coalesce(r.data->>'term','')='' or p_term is null or r.data->>'term'=p_term::text)) then raise exception 'Overlapping fee already exists: %',item->>'name'; end if;
d:=jsonb_build_object('name',trim(item->>'name'),'amount',n,'frequency',item->>'frequency','class',c,'category',cat,'year',p_year,'term',p_term,'compulsory',coalesce((item->>'compulsory')::boolean,true),'instalments',coalesce((item->>'instalments')::boolean,true),'active',true);
if p_edit is null then insert into public.school_records(institution_id,kind,data) values(p_school,'fee',d); else update public.school_records set data=d||jsonb_build_object('active',coalesce((data->>'active')::boolean,true)) where id=p_edit and institution_id=p_school and kind='fee' and data->>'class'=c::text; if not found then raise exception 'Fee not found'; end if; end if;
end loop; end loop; end $$;
revoke all on function public.fin_save_fee_structure(uuid,uuid[],uuid,uuid,jsonb,uuid) from public;
grant execute on function public.fin_save_fee_structure(uuid,uuid[],uuid,uuid,jsonb,uuid) to authenticated;
create or replace function public.fin_bill(p_school uuid,p_student uuid,p_fee uuid,p_period text) returns uuid language plpgsql security definer set search_path='' as $$
declare s jsonb; f jsonb; c text; result uuid; begin
if not public.is_school_owner(p_school) then raise exception 'Owner access required'; end if;
select data into s from public.school_records where id=p_student and institution_id=p_school and kind='student';
select data into f from public.school_records where id=p_fee and institution_id=p_school and kind='fee';
select category into c from public.school_classes where id::text=s->>'class' and institution_id=p_school;
if s is null or f is null or coalesce((f->>'active')::boolean,true)=false or c is null or s->>'class' is distinct from f->>'class' or coalesce(s->>'status','active')<>'active' or coalesce(trim(p_period),'')='' then raise exception 'Invalid student, fee or billing period'; end if;
insert into public.fin_invoices(institution_id,student_id,fee_id,category,student_name,description,period,amount) values(p_school,p_student,p_fee,c,s->>'name',f->>'name',lower(trim(p_period)),(f->>'amount')::numeric) returning id into result; return result; end $$;
