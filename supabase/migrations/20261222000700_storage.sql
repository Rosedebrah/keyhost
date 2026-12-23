-- 0700: storage buckets and policies.
--
-- Every object path starts with the organization id: "<org uuid>/...".
--   public-media  : photos shown on the public site (gallery, logo, hero).
--                   Public URLs; only managers of the organization may write.
--   private-media : inventory, inspection, signature and damage photos,
--                   invoices. Never public; only members of the organization
--                   may read.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('public-media', 'public-media', true, 10485760,
    array['image/jpeg', 'image/png', 'image/webp', 'image/avif']),
  ('private-media', 'private-media', false, 15728640,
    array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

grant execute on function public.storage_path_org(text) to authenticated;

-- public-media ---------------------------------------------------------------

drop policy if exists public_media_select on storage.objects;
create policy public_media_select on storage.objects
  for select to authenticated
  using (bucket_id = 'public-media'
         and public.is_org_member(public.storage_path_org(name)));

drop policy if exists public_media_insert on storage.objects;
create policy public_media_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'public-media'
              and public.can_manage_org(public.storage_path_org(name)));

drop policy if exists public_media_update on storage.objects;
create policy public_media_update on storage.objects
  for update to authenticated
  using (bucket_id = 'public-media'
         and public.can_manage_org(public.storage_path_org(name)))
  with check (bucket_id = 'public-media'
              and public.can_manage_org(public.storage_path_org(name)));

drop policy if exists public_media_delete on storage.objects;
create policy public_media_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'public-media'
         and public.can_manage_org(public.storage_path_org(name)));

-- private-media --------------------------------------------------------------

drop policy if exists private_media_select on storage.objects;
create policy private_media_select on storage.objects
  for select to authenticated
  using (bucket_id = 'private-media'
         and (public.is_org_member(public.storage_path_org(name))
              or (select public.is_super_admin())));

-- Staff upload inspection photos, so any member of a writable organization
-- may add files. Existing files are evidence: no overwrite (no update policy).
drop policy if exists private_media_insert on storage.objects;
create policy private_media_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'private-media'
              and public.can_work_in_org(public.storage_path_org(name)));

drop policy if exists private_media_delete on storage.objects;
create policy private_media_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'private-media'
         and public.can_manage_org(public.storage_path_org(name)));
