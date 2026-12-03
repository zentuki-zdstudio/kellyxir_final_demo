begin;

create table public.kellyxir_expense_suppliers (
  id uuid primary key,
  name text not null check (name = btrim(name) and length(name) between 1 and 120),
  revision integer not null check (revision > 0)
);

create unique index kellyxir_expense_suppliers_name_idx
  on public.kellyxir_expense_suppliers (lower(name));

create table public.kellyxir_expense_documents (
  id uuid primary key,
  supplier_id uuid not null references public.kellyxir_expense_suppliers (id),
  kind text not null check (kind in ('invoice','receipt')),
  document_number text not null default '' check (length(document_number) <= 80),
  amount_cents bigint not null check (amount_cents between 0 and 99999999999),
  issued_on date not null,
  due_on date,
  status text not null check (status in ('unpaid','pending','paid','returned')),
  paid_on date,
  note text not null default '' check (length(note) <= 500),
  attachment_path text unique,
  attachment_name text check (length(attachment_name) between 1 and 180),
  revision integer not null check (revision > 0),
  check ((status = 'paid') = (paid_on is not null)),
  check ((attachment_path is null) = (attachment_name is null)),
  check (attachment_path is null or (
    split_part(attachment_path, '/', 1) = id::text
    and split_part(attachment_path, '/', 2) ~ '^[0-9a-f-]{36}\.(pdf|jpg|png|webp|heic|heif)$'
    and split_part(attachment_path, '/', 3) = ''
  ))
);

create index kellyxir_expense_documents_supplier_idx
  on public.kellyxir_expense_documents (supplier_id);

alter table public.kellyxir_expense_suppliers enable row level security;
alter table public.kellyxir_expense_documents enable row level security;

revoke all on public.kellyxir_expense_suppliers, public.kellyxir_expense_documents from public, anon, authenticated;
grant select, insert, update on public.kellyxir_expense_suppliers, public.kellyxir_expense_documents to authenticated;

create policy "Managers manage expense suppliers"
  on public.kellyxir_expense_suppliers for all to authenticated
  using ((select public.kellyxir_is_manager()))
  with check ((select public.kellyxir_is_manager()));

create policy "Managers manage expense documents"
  on public.kellyxir_expense_documents for all to authenticated
  using ((select public.kellyxir_is_manager()))
  with check ((select public.kellyxir_is_manager()));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('kellyxir-expense-documents', 'kellyxir-expense-documents', false, 10485760,
        array['application/pdf','image/jpeg','image/png','image/webp','image/heic','image/heif']);

create policy "Managers read expense attachments"
  on storage.objects for select to authenticated
  using (bucket_id = 'kellyxir-expense-documents' and (select public.kellyxir_is_manager()));

create policy "Managers upload expense attachments"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'kellyxir-expense-documents' and (select public.kellyxir_is_manager())
    and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(pdf|jpg|png|webp|heic|heif)$');

create policy "Managers remove replaced expense attachments"
  on storage.objects for delete to authenticated
  using (bucket_id = 'kellyxir-expense-documents' and (select public.kellyxir_is_manager())
    and not exists (select 1 from public.kellyxir_expense_documents where attachment_path = storage.objects.name));

commit;
