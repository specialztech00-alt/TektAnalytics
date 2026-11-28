-- M1 / migration 8: audit log. Triggers record who changed what on key tables,
-- with the row before and after. Admins can read it; nobody can edit or delete it.

create table public.audit_log (
  id uuid primary key default gen_random_uuid(),
  actor uuid,
  action text not null,
  table_name text not null,
  row_id uuid,
  before jsonb,
  after jsonb,
  at timestamptz not null default now()
);
create index audit_log_row on public.audit_log (table_name, row_id);

create function public.audit_row() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.audit_log (actor, action, table_name, row_id, before, after)
  values (
    auth.uid(),
    lower(tg_op),
    tg_table_name,
    case when tg_op = 'DELETE' then old.id else new.id end,
    case when tg_op = 'INSERT' then null else to_jsonb(old) end,
    case when tg_op = 'DELETE' then null else to_jsonb(new) end
  );
  return null;
end
$$;

do $$
declare t text;
begin
  foreach t in array array[
    'organisation', 'profile', 'material', 'material_spec',
    'price_observation', 'price_published', 'price_override',
    'project', 'contract_basis', 'base_rate', 'boq_file', 'boq_line',
    'ledger_document', 'macro_reference', 'report', 'report_review'
  ] loop
    execute format(
      'create trigger %I after insert or update or delete on public.%I
         for each row execute function public.audit_row()', t || '_audit', t);
  end loop;
end
$$;

create function public.refuse_update() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception '% rows cannot be changed', tg_table_name;
end
$$;

create trigger audit_log_no_update before update on public.audit_log
  for each row execute function public.refuse_update();
create trigger audit_log_no_delete before delete on public.audit_log
  for each row execute function public.refuse_delete();

alter table public.audit_log enable row level security;

create policy audit_log_select on public.audit_log for select to authenticated
  using (public.has_role('admin'));

revoke all on public.audit_log from anon;
revoke insert, update, delete, truncate on public.audit_log from authenticated;
