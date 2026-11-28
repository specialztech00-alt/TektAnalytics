-- M1 / migration 6: evidence ledger (PRD F6) and macro references (CPI, FX).

create table public.ledger_document (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.project (id),
  doc_type public.ledger_doc_type not null,
  supplier_name text,
  material_spec_id uuid references public.material_spec (id),
  qty numeric(18,4) check (qty is null or qty >= 0),
  amount numeric(18,2) check (amount is null or amount >= 0),
  doc_date date,
  storage_path text not null,
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  uploaded_at timestamptz not null default now(),
  share_anonymised_price boolean not null default false,
  supersedes_id uuid references public.ledger_document (id),
  note text,
  created_by uuid references auth.users (id) default auth.uid()
);

create unique index ledger_document_supersedes_once
  on public.ledger_document (supersedes_id) where supersedes_id is not null;

create function public.ledger_document_before_insert() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.uploaded_at := now();
  new.created_by := auth.uid();
  return new;
end
$$;

-- Append-only (F6.3). The only field that may change is the consent flag, so a
-- client can give or withdraw consent without re-uploading. Corrections are a new
-- document that supersedes the old one.
create function public.ledger_document_before_update() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (to_jsonb(new) - 'share_anonymised_price') is distinct from (to_jsonb(old) - 'share_anonymised_price') then
    raise exception 'ledger documents are append-only: upload a new document that supersedes %', old.id;
  end if;
  return new;
end
$$;

create trigger ledger_document_before_insert before insert on public.ledger_document
  for each row execute function public.ledger_document_before_insert();
create trigger ledger_document_before_update before update on public.ledger_document
  for each row execute function public.ledger_document_before_update();
create trigger ledger_document_no_delete before delete on public.ledger_document
  for each row execute function public.refuse_delete();

alter table public.ledger_document enable row level security;

create policy ledger_document_select on public.ledger_document for select to authenticated
  using (public.can_read_project(project_id));
create policy ledger_document_insert on public.ledger_document for insert to authenticated
  with check (public.has_role('admin', 'collector') and public.can_read_project(project_id));
create policy ledger_document_update on public.ledger_document for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

-- CPI and exchange rate, entered by an admin with their source (F5.1 item 7).
create table public.macro_reference (
  id uuid primary key default gen_random_uuid(),
  kind public.macro_kind not null,
  value numeric(18,6) not null check (value > 0),
  as_of_date date not null,
  source_name text not null check (length(trim(source_name)) > 0),
  source_url text check (source_url is null or source_url ~ '^https?://'),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid()
);

alter table public.macro_reference enable row level security;

create policy macro_reference_select on public.macro_reference for select to authenticated
  using (public.is_staff());
create policy macro_reference_insert on public.macro_reference for insert to authenticated
  with check (public.has_role('admin'));

revoke all on public.ledger_document, public.macro_reference from anon;
