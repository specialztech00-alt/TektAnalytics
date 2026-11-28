-- M1 / migration 2: organisations, user profiles and the helper functions
-- every RLS policy uses. Organisation is the RLS boundary for client data.

create table public.organisation (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  type public.org_type not null,
  plan text not null default 'pilot',
  created_at timestamptz not null default now()
);

create table public.profile (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users (id) on delete cascade,
  org_id uuid not null references public.organisation (id),
  full_name text not null check (length(trim(full_name)) > 0),
  phone text,
  role public.app_role not null,
  qsrbn_number text check (qsrbn_number is null or length(trim(qsrbn_number)) > 0),
  created_at timestamptz not null default now()
);

alter table public.organisation enable row level security;
alter table public.profile enable row level security;

-- Helpers. SECURITY DEFINER so they can read profile without tripping its own RLS;
-- empty search_path so nothing can be hijacked. They return null / false for
-- anonymous users and for logged-in users with no profile.
-- (Named current_app_role, because current_role is a reserved SQL word.)
create function public.current_org() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.org_id from public.profile p where p.user_id = auth.uid()
$$;

create function public.current_app_role() returns public.app_role
language sql stable security definer set search_path = '' as $$
  select p.role from public.profile p where p.user_id = auth.uid()
$$;

create function public.has_role(variadic roles public.app_role[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(public.current_app_role() = any (roles), false)
$$;

create function public.is_staff() returns boolean
language sql stable security definer set search_path = '' as $$
  select public.has_role('admin', 'collector', 'reviewer')
$$;

-- Organisation: staff see all; client users see only their own.
create policy organisation_select on public.organisation for select to authenticated
  using (public.is_staff() or id = public.current_org());
create policy organisation_insert on public.organisation for insert to authenticated
  with check (public.has_role('admin'));
create policy organisation_update on public.organisation for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

-- Profile: you see yourself, people in your organisation, and staff see everyone.
-- Only admins create or change profiles, so nobody can raise their own role.
create policy profile_select on public.profile for select to authenticated
  using (user_id = auth.uid() or public.is_staff() or org_id = public.current_org());
create policy profile_insert on public.profile for insert to authenticated
  with check (public.has_role('admin'));
create policy profile_update on public.profile for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

revoke all on public.organisation, public.profile from anon;
