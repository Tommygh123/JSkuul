create table public.fin_invoices(id uuid primary key default gen_random_uuid(), institution_id uuid not null references public.institutions(id), student_id uuid not null references public.school_records(id), fee_id uuid not null references public.school_records(id), category text not null, student_name text not null, description text not null, period text not null, amount numeric(14,2) not null check(amount>0), created_at timestamptz not null default now(), created_by uuid not null default auth.uid(), unique(institution_id,student_id,fee_id,period));
create table public.fin_payments(id uuid primary key default gen_random_uuid(), invoice_id uuid not null references public.fin_invoices(id), amount numeric(14,2) not null check(amount>0), method text not null check(method in ('Cash','MoMo','Bank')), reference text not null, created_at timestamptz not null default now(), created_by uuid not null default auth.uid());
alter table public.fin_invoices enable row level security;
alter table public.fin_payments enable row level security;
revoke all on public.fin_invoices,public.fin_payments from anon,authenticated;
grant select on public.fin_invoices,public.fin_payments to authenticated;
create policy fin_invoice_read on public.fin_invoices for select to authenticated using(public.is_school_owner(institution_id));
create policy fin_payment_read on public.fin_payments for select to authenticated using(exists(select 1 from public.fin_invoices i where i.id=invoice_id and public.is_school_owner(i.institution_id)));
create function public.fin_bill(p_school uuid,p_student uuid,p_fee uuid,p_period text) returns uuid language plpgsql security definer set search_path='' as $$
declare s jsonb; f jsonb; c text; result uuid; begin
if not public.is_school_owner(p_school) then raise exception 'Owner access required'; end if;
select data into s from public.school_records where id=p_student and institution_id=p_school and kind='student';
select data into f from public.school_records where id=p_fee and institution_id=p_school and kind='fee';
select category into c from public.school_classes where id::text=s->>'class' and institution_id=p_school;
if s is null or f is null or c is null or s->>'class' is distinct from f->>'class' or coalesce(s->>'status','active')<>'active' or coalesce(trim(p_period),'')='' then raise exception 'Invalid student, fee or billing period'; end if;
insert into public.fin_invoices(institution_id,student_id,fee_id,category,student_name,description,period,amount) values(p_school,p_student,p_fee,c,s->>'name',f->>'name',lower(trim(p_period)),(f->>'amount')::numeric) returning id into result; return result; end $$;
create function public.fin_collect(p_invoice uuid,p_amount numeric,p_method text,p_reference text) returns uuid language plpgsql security definer set search_path='' as $$ declare inv public.fin_invoices%rowtype; paid numeric; result uuid; begin
select * into inv from public.fin_invoices where id=p_invoice for update;
if not found or not public.is_school_owner(inv.institution_id) then raise exception 'Owner access required'; end if;
select coalesce(sum(amount),0) into paid from public.fin_payments where invoice_id=p_invoice;
if p_amount is null or p_amount<=0 or p_amount<>round(p_amount,2) or p_amount>inv.amount-paid or coalesce(trim(p_reference),'')='' then raise exception 'Invalid payment amount or reference'; end if;
if exists(select 1 from public.fin_payments where invoice_id=p_invoice and reference=trim(p_reference)) then raise exception 'Duplicate payment reference'; end if;
insert into public.fin_payments(invoice_id,amount,method,reference) values(p_invoice,p_amount,p_method,trim(p_reference)) returning id into result; return result; end $$;
revoke all on function public.fin_bill(uuid,uuid,uuid,text),public.fin_collect(uuid,numeric,text,text) from public;
grant execute on function public.fin_bill(uuid,uuid,uuid,text),public.fin_collect(uuid,numeric,text,text) to authenticated;
