begin;

alter table public.kellyxir_expense_suppliers
  add column ico text check (ico ~ '^[0-9]{8}$'),
  add column dic text not null default '' check (length(dic) <= 24),
  add column address text not null default '' check (length(address) <= 250),
  add column email text not null default '' check (length(email) <= 200);

create unique index kellyxir_expense_suppliers_ico_idx
  on public.kellyxir_expense_suppliers (ico) where ico is not null;

alter table public.kellyxir_expense_documents
  add column category text not null default 'other' check (category in ('food','drinks','equipment','cleaning','other')),
  add column paid_amount_cents bigint check (paid_amount_cents between 0 and 99999999999),
  add column return_reason text not null default '' check (length(return_reason) <= 250),
  add column created_at timestamptz not null default now(),
  add column line_items jsonb not null default '[]',
  add column lines_complete boolean not null default false,
  drop constraint kellyxir_expense_documents_status_check,
  drop constraint kellyxir_expense_documents_check;

update public.kellyxir_expense_documents set status = 'unpaid' where status = 'pending';
update public.kellyxir_expense_documents set paid_amount_cents = amount_cents where status = 'paid';

alter table public.kellyxir_expense_documents
  add constraint kellyxir_expense_documents_status_check check (status in ('unpaid','paid','returned')),
  add constraint kellyxir_expense_documents_payment_check check (
    (paid_on is null) = (paid_amount_cents is null)
    and (status <> 'paid' or paid_on is not null)
    and (status <> 'unpaid' or paid_on is null)
  ),
  add constraint kellyxir_expense_documents_items_check check (
    case when jsonb_typeof(line_items) = 'array' then
      jsonb_array_length(line_items) <= 30
      and (not lines_complete or jsonb_array_length(line_items) > 0)
      and not jsonb_path_exists(line_items, '$[*] ? (
        @.type() != "object" ||
        !(exists(@.name)) || @.name.type() != "string" || !(@.name like_regex "^.{1,100}$") ||
        !(exists(@.unit)) || @.unit.type() != "string" || !(@.unit == "ks" || @.unit == "kg" || @.unit == "l") ||
        !(exists(@.quantity_milli)) || @.quantity_milli.type() != "number" ||
        @.quantity_milli < 1 || @.quantity_milli > 1000000000 || @.quantity_milli.floor() != @.quantity_milli ||
        !(exists(@.amount_cents)) || @.amount_cents.type() != "number" ||
        @.amount_cents < 0 || @.amount_cents > 99999999999 || @.amount_cents.floor() != @.amount_cents
      )')
    else false end
  );

commit;
