-- M1 / migration 9: private file buckets. Files are stored under
-- "<project_id>/<file name>", and access follows project access.
-- The app shares files only through short-lived signed URLs.
-- (The RLS policies for each table live in that table's own migration, so every
-- table has RLS from the moment it exists.)

insert into storage.buckets (id, name, public) values
  ('evidence', 'evidence', false),
  ('boq', 'boq', false),
  ('reports', 'reports', false)
on conflict (id) do nothing;

-- Returns null instead of failing when a path's first folder isn't a UUID.
create function public.try_uuid(value text) returns uuid
language plpgsql immutable set search_path = '' as $$
begin
  return value::uuid;
exception when invalid_text_representation then
  return null;
end
$$;

create function public.storage_project_id(object_name text) returns uuid
language sql immutable set search_path = '' as $$
  select public.try_uuid((storage.foldername(object_name))[1])
$$;

create policy tekt_files_select on storage.objects for select to authenticated
  using (bucket_id in ('evidence', 'boq', 'reports')
         and public.can_read_project(public.storage_project_id(name)));

create policy tekt_evidence_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'evidence'
              and public.has_role('admin', 'collector')
              and public.can_read_project(public.storage_project_id(name)));

create policy tekt_admin_files_insert on storage.objects for insert to authenticated
  with check (bucket_id in ('boq', 'reports')
              and public.has_role('admin')
              and public.can_read_project(public.storage_project_id(name)));

-- No update or delete policies: uploaded files can't be replaced or removed.
