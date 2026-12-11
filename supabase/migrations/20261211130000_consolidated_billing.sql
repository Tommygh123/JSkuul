-- Preserve original fee lines and payment allocations; assign a shared invoice number.
create sequence public.fin_document_seq;
alter table public.fin_invoices add column invoice_number text;
alter table public.fin_payments add column receipt_number text, add column external_reference text;
create function public.fin_number(p_school uuid,p_kind text) returns text language sql volatile security definer set search_path='' as $$ select 'SCH-'||replace(p_school::text,'-','')||'-'||p_kind||'-'||extract(year from current_date)::text||'-'||nextval('public.fin_document_seq')::text $$;
revoke all on function public.fin_number(uuid,text) from public,authenticated;
create table public.fin_invoice_headers(id uuid primary key default gen_random_uuid(), institution_id uuid not null references public.institutions(id),student_id uuid not null references public.school_records(id),period text not null,number text not null unique,unique(institution_id,student_id,period));
alter table public.fin_invoice_headers enable row level security;
revoke all on public.fin_invoice_headers from anon,authenticated;
insert into public.fin_invoice_headers(institution_id,student_id,period,number) select institution_id,student_id,period,public.fin_number(institution_id,'INV') from (select distinct institution_id,student_id,period from public.fin_invoices) s;
update public.fin_invoices i set invoice_number=h.number from public.fin_invoice_headers h where (i.institution_id,i.student_id,i.period)=(h.institution_id,h.student_id,h.period);
create function public.fin_attach_header() returns trigger language plpgsql security definer set search_path='' as $$ begin
insert into public.fin_invoice_headers(institution_id,student_id,period,number) values(new.institution_id,new.student_id,new.period,public.fin_number(new.institution_id,'INV')) on conflict(institution_id,student_id,period) do nothing;
select number into new.invoice_number from public.fin_invoice_headers where institution_id=new.institution_id and student_id=new.student_id and period=new.period; return new; end $$;
revoke all on function public.fin_attach_header() from public;
create trigger fin_attach_header before insert on public.fin_invoices for each row execute function public.fin_attach_header();
alter table public.fin_invoices alter column invoice_number set not null;
update public.fin_payments p set receipt_number=public.fin_number(i.institution_id,'RCT') from public.fin_invoices i where i.id=p.invoice_id;
create function public.fin_collect_group(p_number text,p_amount numeric,p_method text,p_external text,p_request uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare h public.fin_invoice_headers%rowtype; r record; remaining numeric; take numeric; ref text; rec text; due numeric; begin
select * into h from public.fin_invoice_headers where number=p_number;
if not found or not public.is_school_owner(h.institution_id) then raise exception 'Owner access required'; end if;
perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(h.institution_id::text,0));
if p_request is null then raise exception 'Request ID required'; end if;
if exists(select 1 from public.fin_payment_requests where id=p_request) then raise exception 'Payment request already posted; refresh receipts'; end if;
select coalesce(sum(i.amount-coalesce((select sum(p.amount) from public.fin_payments p where p.invoice_id=i.id),0)),0) into due from public.fin_invoices i where i.invoice_number=p_number;
if p_amount is null or p_amount<=0 or p_amount<>round(p_amount,2) or p_amount>due then raise exception 'Invalid payment amount'; end if;
if p_method not in ('Cash','MoMo','Bank') then raise exception 'Invalid method'; end if;
ref:=public.fin_number(h.institution_id,'PAY'); rec:=public.fin_number(h.institution_id,'RCT'); remaining:=p_amount;
insert into public.fin_payment_requests values(p_request,h.institution_id,ref,rec);
for r in select i.id,i.amount-coalesce((select sum(p.amount) from public.fin_payments p where p.invoice_id=i.id),0) balance from public.fin_invoices i where i.invoice_number=p_number order by i.created_at,i.id loop
 take:=least(remaining,r.balance); if take>0 then insert into public.fin_payments(invoice_id,amount,method,reference,receipt_number,external_reference) values(r.id,take,p_method,ref,rec,nullif(trim(p_external),'')); remaining:=remaining-take; end if; exit when remaining=0;
end loop;
if remaining<>0 then raise exception 'Allocation failed'; end if;
return jsonb_build_object('reference',ref,'receipt_number',rec); end $$;
create table public.fin_payment_requests(id uuid primary key,institution_id uuid not null references public.institutions(id),reference text not null unique,receipt_number text not null unique);
alter table public.fin_payment_requests enable row level security;
revoke all on public.fin_payment_requests from anon,authenticated;
revoke execute on function public.fin_collect(uuid,numeric,text,text) from authenticated;
revoke all on function public.fin_collect_group(text,numeric,text,text,uuid) from public;
grant execute on function public.fin_collect_group(text,numeric,text,text,uuid) to authenticated;
