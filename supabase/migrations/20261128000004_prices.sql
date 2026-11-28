-- M1 / migration 4: price observations (what collectors record) and published
-- prices (what the public page and reports use). PRD F1, section 5.

create table public.price_observation (
  id uuid primary key default gen_random_uuid(),
  material_spec_id uuid not null references public.material_spec (id),
  raw_price numeric(18,2) not null check (raw_price > 0),
  raw_unit text not null check (length(trim(raw_unit)) > 0),
  normalised_price numeric(18,2) not null check (normalised_price > 0),
  state text not null check (length(trim(state)) > 0),
  city text not null check (length(trim(city)) > 0),
  area text,
  delivery_basis public.delivery_basis not null,
  vat public.vat_treatment not null default 'unknown',
  source_type public.source_type not null,
  source_name text not null check (length(trim(source_name)) > 0),
  source_url text check (source_url is null or source_url ~ '^https?://'),
  observed_on date not null,
  evidence_path text,
  status public.observation_status not null default 'pending',
  supersedes_id uuid references public.price_observation (id),
  notes text,
  reviewed_by uuid references auth.users (id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid()
);

-- An observation can be corrected (superseded) only once; corrections chain.
create unique index price_observation_supersedes_once
  on public.price_observation (supersedes_id) where supersedes_id is not null;
create index price_observation_window
  on public.price_observation (material_spec_id, city, delivery_basis, observed_on);

-- On insert: status always starts 'pending', the normalised price is computed
-- here (never trusted from the client), and future dates are refused.
create function public.price_observation_before_insert() returns trigger
language plpgsql set search_path = '' as $$
declare conv numeric(18,6);
begin
  if new.observed_on > current_date then
    raise exception 'observed_on % is in the future', new.observed_on;
  end if;
  select ms.conversion_to_standard into conv
    from public.material_spec ms where ms.id = new.material_spec_id;
  if conv is null then
    raise exception 'unknown material_spec_id %', new.material_spec_id;
  end if;
  new.normalised_price := round(new.raw_price / conv, 2);
  new.status := 'pending';
  new.reviewed_by := null;
  new.reviewed_at := null;
  new.review_note := null;
  new.created_at := now();
  new.created_by := auth.uid();
  return new;
end
$$;

-- Append-only: only the review decision may change, along allowed paths.
-- Any other edit must be a new row that supersedes this one.
create function public.price_observation_before_update() returns trigger
language plpgsql set search_path = '' as $$
declare review_cols text[] := array['status', 'reviewed_by', 'reviewed_at', 'review_note'];
begin
  if (to_jsonb(new) - review_cols) is distinct from (to_jsonb(old) - review_cols) then
    raise exception 'price observations are append-only: insert a new row that supersedes %', old.id;
  end if;
  if new.status is distinct from old.status and not (
       (old.status = 'pending' and new.status in ('accepted', 'rejected', 'flagged'))
    or (old.status = 'flagged' and new.status in ('accepted', 'rejected'))
  ) then
    raise exception 'status cannot change from % to %', old.status, new.status;
  end if;
  new.reviewed_by := auth.uid();
  new.reviewed_at := now();
  return new;
end
$$;

create function public.refuse_delete() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception '% rows cannot be deleted', tg_table_name;
end
$$;

create trigger price_observation_before_insert before insert on public.price_observation
  for each row execute function public.price_observation_before_insert();
create trigger price_observation_before_update before update on public.price_observation
  for each row execute function public.price_observation_before_update();
create trigger price_observation_no_delete before delete on public.price_observation
  for each row execute function public.refuse_delete();

alter table public.price_observation enable row level security;

-- Staff only. Collectors and admins record; only admins decide (accept/reject/flag).
create policy price_observation_select on public.price_observation for select to authenticated
  using (public.is_staff());
create policy price_observation_insert on public.price_observation for insert to authenticated
  with check (public.has_role('admin', 'collector'));
create policy price_observation_update on public.price_observation for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

revoke all on public.price_observation from anon;

-- Published prices: built by recompute_published_prices() (M2), never by hand.
-- No insert/update/delete policies, so normal users cannot write here at all.
create table public.price_published (
  id uuid primary key default gen_random_uuid(),
  material_spec_id uuid not null references public.material_spec (id),
  city text not null,
  delivery_basis public.delivery_basis not null,
  window_start date not null,
  window_end date not null,
  median numeric(18,2) not null check (median > 0),
  p25 numeric(18,2) not null,
  p75 numeric(18,2) not null,
  source_count integer not null check (source_count >= 0),
  newest_observed_on date not null,
  confidence public.confidence_level not null,
  is_stale boolean not null,
  method_version text not null,
  observation_ids uuid[] not null default '{}',
  computed_at timestamptz not null default now(),
  check (window_start <= window_end),
  check (p25 <= median and median <= p75)
);

create trigger price_published_no_delete before delete on public.price_published
  for each row execute function public.refuse_delete();

alter table public.price_published enable row level security;

-- The public sees only non-stale prices (F1.7); logged-in users see all.
create policy price_published_select_public on public.price_published for select to anon
  using (not is_stale);
create policy price_published_select_auth on public.price_published for select to authenticated
  using (true);

revoke insert, update, delete, truncate on public.price_published from anon, authenticated;
