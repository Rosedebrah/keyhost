-- 0400: access helper functions and integrity triggers.
--
-- Helpers are SECURITY DEFINER so policies can call them without recursive
-- row level security on memberships. They take no input from the client
-- except an organization id, and they only ever answer "yes or no" for the
-- signed-in user (auth.uid()).

---------------------------------------------------------------------------
-- Who is the caller?
---------------------------------------------------------------------------

create or replace function public.is_super_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.platform_admins pa where pa.user_id = (select auth.uid())
  );
$$;

-- The caller's active role in an organization, or null.
create or replace function public.org_role(org_id uuid)
returns public.member_role
language sql
stable
security definer
set search_path = ''
as $$
  select m.role
  from public.memberships m
  where m.organization_id = org_id
    and m.user_id = (select auth.uid())
    and m.status = 'active';
$$;

create or replace function public.is_org_member(org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.org_role(org_id) is not null;
$$;

create or replace function public.is_org_manager(org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.org_role(org_id) in ('owner', 'manager'), false);
$$;

create or replace function public.is_org_owner(org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.org_role(org_id) = 'owner', false);
$$;

-- Content can only change while the organization is paid up (trial, active,
-- or inside the grace period). pending_setup, suspended and cancelled are
-- read-only.
create or replace function public.org_is_writable(org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.organizations o
    where o.id = org_id and o.status in ('trial', 'active', 'past_due')
  );
$$;

-- Shorthands used by the policies.
create or replace function public.can_manage_org(org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_org_manager(org_id) and public.org_is_writable(org_id);
$$;

create or replace function public.can_work_in_org(org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_org_member(org_id) and public.org_is_writable(org_id);
$$;

-- Organization id from a storage path "<org uuid>/...", or null if the
-- first segment is not a uuid (so a malformed path never matches anyone).
create or replace function public.storage_path_org(path text)
returns uuid
language plpgsql
immutable
set search_path = ''
as $$
declare
  first_segment text := split_part(path, '/', 1);
begin
  if first_segment ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return first_segment::uuid;
  end if;
  return null;
end;
$$;

---------------------------------------------------------------------------
-- Audit helper (internal: not callable through the API)
---------------------------------------------------------------------------

create or replace function public.write_audit(
  p_organization_id uuid,
  p_action          text,
  p_target_table    text default null,
  p_target_id       text default null,
  p_details         jsonb default '{}'::jsonb
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.audit_log (organization_id, actor_id, action, target_table, target_id, details)
  values (p_organization_id, (select auth.uid()), p_action, p_target_table, p_target_id,
          coalesce(p_details, '{}'::jsonb));
$$;

revoke execute on function public.write_audit(uuid, text, text, text, jsonb) from public, anon, authenticated;

---------------------------------------------------------------------------
-- Integrity triggers
---------------------------------------------------------------------------

-- Organizations: normalise and validate slug and timezone, track status time.
create or replace function public.organizations_validate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.slug := lower(btrim(new.slug));

  if tg_op = 'INSERT' or new.slug is distinct from old.slug then
    if exists (select 1 from public.reserved_slugs r where r.slug = new.slug) then
      raise exception 'slug_reserved' using errcode = 'P0001';
    end if;
  end if;

  if tg_op = 'INSERT' or new.timezone is distinct from old.timezone then
    if not exists (select 1 from pg_catalog.pg_timezone_names tz where tz.name = new.timezone) then
      raise exception 'invalid_timezone' using errcode = 'P0001';
    end if;
  end if;

  if tg_op = 'UPDATE' and new.status is distinct from old.status then
    new.status_changed_at := now();
  end if;

  return new;
end;
$$;

drop trigger if exists organizations_validate on public.organizations;
create trigger organizations_validate before insert or update on public.organizations
  for each row execute function public.organizations_validate();

-- Memberships: organization and user never change, and an organization must
-- always keep at least one active owner.
create or replace function public.memberships_protect()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid := old.organization_id;
begin
  if tg_op = 'UPDATE' and (new.organization_id <> old.organization_id or new.user_id <> old.user_id) then
    raise exception 'membership_immutable' using errcode = 'P0001';
  end if;

  if old.role = 'owner' and old.status = 'active'
     and (tg_op = 'DELETE' or new.role <> 'owner' or new.status <> 'active') then
    -- Skip the check when the whole organization is being deleted.
    if exists (select 1 from public.organizations o where o.id = v_org) then
      -- Lock the organization row so two owners cannot demote each other
      -- at the same moment and leave nobody in charge.
      perform 1 from public.organizations o where o.id = v_org for update;
      if not exists (
        select 1 from public.memberships m
        where m.organization_id = v_org and m.role = 'owner' and m.status = 'active'
          and m.id <> old.id
      ) then
        raise exception 'last_owner'
          using errcode = 'P0001',
                hint = 'An organization must always have at least one active owner.';
      end if;
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

drop trigger if exists memberships_protect on public.memberships;
create trigger memberships_protect before update or delete on public.memberships
  for each row execute function public.memberships_protect();

-- Completed inspections are locked: no change to the inspection, its items
-- or its photos, even by the service role.
create or replace function public.inspections_lock()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- When the whole organization is deleted (end of the 30-day export
  -- window) the cascade must be allowed through.
  if old.status = 'completed'
     and exists (select 1 from public.organizations o where o.id = old.organization_id) then
    raise exception 'inspection_locked' using errcode = 'P0001';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

drop trigger if exists inspections_lock on public.inspections;
create trigger inspections_lock before update or delete on public.inspections
  for each row execute function public.inspections_lock();

create or replace function public.inspection_children_lock()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_inspection uuid := case when tg_op = 'DELETE' then old.inspection_id else new.inspection_id end;
begin
  -- Allow cascades when the parent inspection itself is being deleted.
  if exists (
    select 1 from public.inspections i where i.id = v_inspection and i.status = 'completed'
  ) then
    raise exception 'inspection_locked' using errcode = 'P0001';
  end if;
  if tg_op = 'UPDATE' and old.inspection_id <> new.inspection_id then
    raise exception 'inspection_locked' using errcode = 'P0001';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

drop trigger if exists inspection_items_lock on public.inspection_items;
create trigger inspection_items_lock before insert or update or delete on public.inspection_items
  for each row execute function public.inspection_children_lock();

drop trigger if exists inspection_photos_lock on public.inspection_photos;
create trigger inspection_photos_lock before insert or update or delete on public.inspection_photos
  for each row execute function public.inspection_children_lock();

-- Audit log rows can never be changed or removed through the API.
create or replace function public.audit_log_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'audit_log_is_append_only' using errcode = 'P0001';
end;
$$;

drop trigger if exists audit_log_append_only on public.audit_log;
create trigger audit_log_append_only before update or delete on public.audit_log
  for each row
  when (pg_trigger_depth() = 0 and current_user <> 'postgres')
  execute function public.audit_log_append_only();
