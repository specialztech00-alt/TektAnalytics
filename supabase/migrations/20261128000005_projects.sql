-- M1 / migration 5: projects, contract basis, base rates, BOQ, and stale-price
-- overrides. PRD F2, F3, F1.6. Client users read only their own organisation's
-- projects; staff read all; only admins write.

create table public.project (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organisation (id),
  name text not null check (length(trim(name)) > 0),
  state text not null,
  city text not null,
  client_name text not null,
  contractor_name text,
  contract_sum numeric(18,2) check (contract_sum is null or contract_sum >= 0),
  base_date date not null,
  status public.project_status not null default 'setup',
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid()
);

alter table public.project enable row level security;

-- True when the current user may read this project. Used by every child table.
create function public.can_read_project(pid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.project p
    where p.id = pid and (public.is_staff() or p.org_id = public.current_org())
  )
$$;

create policy project_select on public.project for select to authenticated
  using (public.is_staff() or org_id = public.current_org());
create policy project_insert on public.project for insert to authenticated
  with check (public.has_role('admin'));
create policy project_update on public.project for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

-- Contract terms as provided by the client (F2.2). contract_type and
-- fluctuation_provision may be blank while setting up; reports need both (M7).
create table public.contract_basis (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null unique references public.project (id),
  contract_form public.contract_form,
  contract_type public.contract_type,
  fluctuation_provision public.fluctuation_provision,
  threshold_pct numeric(18,6) check (threshold_pct is null or (threshold_pct >= 0 and threshold_pct <= 100)),
  threshold_mode public.threshold_mode,
  two_way boolean not null default true,
  listed_material_ids uuid[] not null default '{}',
  base_price_list_path text,
  fx_clause boolean not null default false,
  notice_period_days integer check (notice_period_days is null or notice_period_days >= 0),
  payment_terms_text text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid(),
  updated_at timestamptz not null default now(),
  check (fluctuation_provision is distinct from 'threshold'
         or (threshold_pct is not null and threshold_mode is not null)),
  check (fluctuation_provision is distinct from 'listed_items'
         or cardinality(listed_material_ids) > 0)
);

create table public.base_rate (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.project (id),
  material_spec_id uuid not null references public.material_spec (id),
  base_rate numeric(18,2) not null check (base_rate > 0),
  source public.base_rate_source not null,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid(),
  unique (project_id, material_spec_id, source)
);

create table public.boq_file (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.project (id),
  storage_path text not null,
  original_name text not null,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid()
);

create table public.boq_line (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.project (id),
  boq_file_id uuid references public.boq_file (id),
  item_ref text,
  description text not null,
  unit text,
  qty numeric(18,4) check (qty is null or qty >= 0),
  budget_rate numeric(18,2) check (budget_rate is null or budget_rate >= 0),
  amount numeric(18,2),
  material_spec_id uuid references public.material_spec (id),
  is_key_line boolean not null default false,
  planned_purchase_date date,
  qty_bought_to_date numeric(18,4) check (qty_bought_to_date is null or qty_bought_to_date >= 0),
  line_kind public.line_kind not null default 'other',
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid(),
  check (material_spec_id is null or line_kind = 'material'),
  check (not is_key_line or line_kind = 'material')
);
create index boq_line_project on public.boq_line (project_id);

alter table public.contract_basis enable row level security;
alter table public.base_rate enable row level security;
alter table public.boq_file enable row level security;
alter table public.boq_line enable row level security;

create policy contract_basis_select on public.contract_basis for select to authenticated
  using (public.can_read_project(project_id));
create policy contract_basis_insert on public.contract_basis for insert to authenticated
  with check (public.has_role('admin'));
create policy contract_basis_update on public.contract_basis for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

create policy base_rate_select on public.base_rate for select to authenticated
  using (public.can_read_project(project_id));
create policy base_rate_insert on public.base_rate for insert to authenticated
  with check (public.has_role('admin'));
create policy base_rate_update on public.base_rate for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

create policy boq_file_select on public.boq_file for select to authenticated
  using (public.can_read_project(project_id));
create policy boq_file_insert on public.boq_file for insert to authenticated
  with check (public.has_role('admin'));

create policy boq_line_select on public.boq_line for select to authenticated
  using (public.can_read_project(project_id));
create policy boq_line_insert on public.boq_line for insert to authenticated
  with check (public.has_role('admin'));
create policy boq_line_update on public.boq_line for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));
create policy boq_line_delete on public.boq_line for delete to authenticated
  using (public.has_role('admin'));

-- Stale-price override (F1.6): an admin's logged decision with a written reason.
create table public.price_override (
  id uuid primary key default gen_random_uuid(),
  price_published_id uuid not null references public.price_published (id),
  project_id uuid not null references public.project (id),
  reason text not null check (length(trim(reason)) >= 10),
  approved_by uuid not null references auth.users (id) default auth.uid(),
  created_at timestamptz not null default now()
);

create trigger price_override_no_delete before delete on public.price_override
  for each row execute function public.refuse_delete();

alter table public.price_override enable row level security;

create policy price_override_select on public.price_override for select to authenticated
  using (public.can_read_project(project_id));
create policy price_override_insert on public.price_override for insert to authenticated
  with check (public.has_role('admin') and approved_by = auth.uid());

revoke all on public.project, public.contract_basis, public.base_rate,
  public.boq_file, public.boq_line, public.price_override from anon;
