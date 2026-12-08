create function public.fin_class_bill(p_school uuid,p_classes uuid[],p_year uuid,p_term uuid,p_preview boolean default true) returns jsonb language plpgsql security definer set search_path='' as $$
declare y jsonb; t jsonb; n integer; total numeric; k text; begin
if not public.is_school_owner(p_school) then raise exception 'Owner access required'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text,0));
select data into y from public.school_records where id=p_year and institution_id=p_school and kind='year';
select data into t from public.school_records where id=p_term and institution_id=p_school and kind='term' and data->>'year'=p_year::text;
if y is null or t is null or coalesce(cardinality(p_classes),0)=0 then raise exception 'Select valid year, term and classes'; end if;
if exists(select 1 from unnest(p_classes) c where not exists(select 1 from public.school_classes where id=c and institution_id=p_school)) then raise exception 'Invalid class'; end if;
k:='term:'||p_term::text;
-- Legacy free-text invoices must be reviewed before automated billing.
if exists(select 1 from public.fin_invoices i join public.school_records s on s.id=i.student_id where i.institution_id=p_school and s.data->>'class' in (select unnest(p_classes)::text) and i.period not like 'term:%') then raise exception 'Legacy invoices exist for selected classes; reconcile billing periods before bulk billing'; end if;
with candidates as (select s.id student_id,f.id fee_id,c.category,s.data->>'name' student_name,f.data->>'name' description,(f.data->>'amount')::numeric amount from public.school_records s join public.school_classes c on c.id::text=s.data->>'class' and c.institution_id=p_school join public.school_records f on f.institution_id=p_school and f.kind='fee' and f.data->>'class'=c.id::text where s.institution_id=p_school and s.kind='student' and c.id=any(p_classes) and s.data->>'year'=p_year::text and coalesce(s.data->>'status','active')='active' and f.data->>'year'=p_year::text and (coalesce(f.data->>'term','')='' or f.data->>'term'=p_term::text) and coalesce((f.data->>'active')::boolean,true) and coalesce((f.data->>'compulsory')::boolean,true) and f.data->>'frequency'='termly' and not exists(select 1 from public.fin_invoices i where i.institution_id=p_school and i.student_id=s.id and i.fee_id=f.id and i.period=k)), inserted as (insert into public.fin_invoices(institution_id,student_id,fee_id,category,student_name,description,period,amount) select p_school,student_id,fee_id,category,student_name,description,k,amount from candidates where not p_preview on conflict(institution_id,student_id,fee_id,period) do nothing returning amount) select count(*),coalesce(sum(amount),0) into n,total from (select amount from candidates where p_preview union all select amount from inserted) q;
return jsonb_build_object('lines',n,'total',total); end $$;
revoke all on function public.fin_class_bill(uuid,uuid[],uuid,uuid,boolean) from public;
grant execute on function public.fin_class_bill(uuid,uuid[],uuid,uuid,boolean) to authenticated;
-- Retire free-text billing endpoint to avoid bypassing canonical periods.
revoke execute on function public.fin_bill(uuid,uuid,uuid,text) from authenticated;
create function public.school_generate_calendar(p_school uuid,p_name text,p_dates jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare y uuid; a date; b date; prev date; first_date date; j integer; begin
if not public.is_school_owner(p_school) then raise exception 'Owner access required'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school::text,0));
if p_name !~ '^[0-9]{4}/[0-9]{4}$' or jsonb_array_length(p_dates)<>3 then raise exception 'Invalid calendar'; end if;
for j in 0..2 loop a:=(p_dates->j->>0)::date; b:=(p_dates->j->>1)::date; if a is null or b is null or a>b or (prev is not null and a<=prev) then raise exception 'Invalid or overlapping term dates'; end if; if j=0 then first_date:=a; end if; prev:=b; end loop;
if exists(select 1 from public.school_records where institution_id=p_school and kind='year' and (data->>'name'=p_name or ((data->>'start')::date<=b and (data->>'end')::date>=first_date))) then raise exception 'Academic year already exists or overlaps'; end if;
insert into public.school_records(institution_id,kind,data) values(p_school,'year',jsonb_build_object('name',p_name,'start',first_date,'end',b)) returning id into y;
for j in 0..2 loop insert into public.school_records(institution_id,kind,data) values(p_school,'term',jsonb_build_object('name','Term '||(j+1),'year',y,'start',p_dates->j->>0,'end',p_dates->j->>1)); end loop; return y; end $$;
revoke all on function public.school_generate_calendar(uuid,text,jsonb) from public;
grant execute on function public.school_generate_calendar(uuid,text,jsonb) to authenticated;
