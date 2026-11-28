-- M1 / migration 7: evidence reports and QS reviews (PRD F5).
-- A signed report is locked by a trigger, so it can't be changed through the UI
-- or the API, by anyone. Changes after signing go into version N+1.

create table public.report (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.project (id),
  version integer not null check (version > 0),
  status public.report_status not null default 'draft',
  method_version text not null check (length(trim(method_version)) > 0),
  totals jsonb not null default '{}',
  inputs jsonb not null default '{}',
  pdf_path text,
  pdf_sha256 text check (pdf_sha256 is null or pdf_sha256 ~ '^[0-9a-f]{64}$'),
  xlsx_path text,
  signed_at timestamptz,
  signed_by uuid references auth.users (id),
  signer_name text,
  signer_qsrbn text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid(),
  unique (project_id, version)
);

create function public.report_before_insert() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.status := 'draft';
  new.signed_at := null;
  new.signed_by := null;
  new.signer_name := null;
  new.signer_qsrbn := null;
  new.created_by := auth.uid();
  return new;
end
$$;

-- Status path: draft -> in_review -> signed, or in_review -> returned -> draft.
-- Admins move drafts; reviewers sign or return. Content changes only in draft.
create function public.report_before_update() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  workflow_cols text[] := array['status', 'signed_at', 'signed_by', 'signer_name', 'signer_qsrbn'];
  signer record;
begin
  if old.status = 'signed' then
    raise exception 'report % version % is signed and locked; create version %',
      old.id, old.version, old.version + 1;
  end if;

  -- Signing stamps are written here only, never taken from the client.
  new.signed_at := old.signed_at;
  new.signed_by := old.signed_by;
  new.signer_name := old.signer_name;
  new.signer_qsrbn := old.signer_qsrbn;

  if (to_jsonb(new) - workflow_cols) is distinct from (to_jsonb(old) - workflow_cols)
     and old.status <> 'draft' then
    raise exception 'report content can only change while it is a draft';
  end if;

  if new.status is distinct from old.status then
    if old.status = 'draft' and new.status = 'in_review' and public.has_role('admin') then
      null;
    elsif old.status = 'returned' and new.status = 'draft' and public.has_role('admin') then
      null;
    elsif old.status = 'in_review' and new.status = 'returned' and public.has_role('reviewer') then
      null;
    elsif old.status = 'in_review' and new.status = 'signed' and public.has_role('reviewer') then
      select p.full_name, p.qsrbn_number into signer
        from public.profile p where p.user_id = auth.uid();
      if signer.qsrbn_number is null then
        raise exception 'a QSRBN registration number is required on the reviewer profile before signing';
      end if;
      if new.pdf_path is null or new.pdf_sha256 is null then
        raise exception 'a report needs its final PDF and SHA-256 hash before signing';
      end if;
      new.signed_at := now();
      new.signed_by := auth.uid();
      new.signer_name := signer.full_name;
      new.signer_qsrbn := signer.qsrbn_number;
    else
      raise exception 'report status cannot change from % to % for this user', old.status, new.status;
    end if;
  end if;
  return new;
end
$$;

create trigger report_before_insert before insert on public.report
  for each row execute function public.report_before_insert();
create trigger report_before_update before update on public.report
  for each row execute function public.report_before_update();
create trigger report_no_delete before delete on public.report
  for each row execute function public.refuse_delete();

alter table public.report enable row level security;

create policy report_select on public.report for select to authenticated
  using (public.can_read_project(project_id));
create policy report_insert on public.report for insert to authenticated
  with check (public.has_role('admin'));
create policy report_update on public.report for update to authenticated
  using (public.has_role('admin', 'reviewer')) with check (public.has_role('admin', 'reviewer'));

create table public.report_review (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.report (id),
  reviewer_id uuid not null references auth.users (id) default auth.uid(),
  decision public.review_decision not null,
  comments text,
  signed_at timestamptz,
  created_at timestamptz not null default now()
);

create trigger report_review_no_delete before delete on public.report_review
  for each row execute function public.refuse_delete();

alter table public.report_review enable row level security;

create policy report_review_select on public.report_review for select to authenticated
  using (exists (select 1 from public.report r where r.id = report_id));
create policy report_review_insert on public.report_review for insert to authenticated
  with check (public.has_role('reviewer') and reviewer_id = auth.uid());

revoke all on public.report, public.report_review from anon;
