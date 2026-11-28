-- M1 / migration 3: material catalogue. Public can read it (it powers the public
-- price page); only admins change it. The catalogue itself is seeded separately,
-- after the owner confirms the list (seed/catalogue.sql).

create table public.material (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (length(trim(name)) > 0),
  category text not null check (length(trim(category)) > 0),
  standard_unit text not null check (length(trim(standard_unit)) > 0),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid()
);

-- conversion_to_standard = how many of the material's standard units one spec unit
-- holds. Example: standard unit "tonne", spec unit "trip (20 tonnes)" -> 20.
-- normalised price = raw price / conversion_to_standard.
create table public.material_spec (
  id uuid primary key default gen_random_uuid(),
  material_id uuid not null references public.material (id),
  spec_label text not null check (length(trim(spec_label)) > 0),
  unit text not null check (length(trim(unit)) > 0),
  conversion_to_standard numeric(18,6) not null check (conversion_to_standard > 0),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid(),
  unique (material_id, spec_label, unit)
);

alter table public.material enable row level security;
alter table public.material_spec enable row level security;

create policy material_select on public.material for select to anon, authenticated using (true);
create policy material_insert on public.material for insert to authenticated with check (public.has_role('admin'));
create policy material_update on public.material for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

create policy material_spec_select on public.material_spec for select to anon, authenticated using (true);
create policy material_spec_insert on public.material_spec for insert to authenticated with check (public.has_role('admin'));
create policy material_spec_update on public.material_spec for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

revoke insert, update, delete, truncate on public.material, public.material_spec from anon;
