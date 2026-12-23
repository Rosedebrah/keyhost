-- 0600: the only ways to create organizations and change team access.
-- Each function checks the caller itself and writes an audit entry.
-- Errors are short codes (slug_taken, not_allowed, ...) that the app turns
-- into friendly, translated messages.

---------------------------------------------------------------------------
-- Slugs
---------------------------------------------------------------------------

-- Returns null when the slug can be used, otherwise one of:
-- invalid_format, reserved, taken.
create or replace function public.slug_problem(p_slug text)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_slug text := lower(btrim(coalesce(p_slug, '')));
begin
  if v_slug !~ '^[a-z0-9][a-z0-9-]{1,28}[a-z0-9]$' or v_slug ~ '--' then
    return 'invalid_format';
  end if;
  if exists (select 1 from public.reserved_slugs r where r.slug = v_slug) then
    return 'reserved';
  end if;
  if exists (select 1 from public.organizations o where o.slug = v_slug) then
    return 'taken';
  end if;
  return null;
end;
$$;

revoke execute on function public.slug_problem(text) from public, anon;
grant execute on function public.slug_problem(text) to authenticated;

---------------------------------------------------------------------------
-- Create an organization (the caller becomes its owner)
---------------------------------------------------------------------------

create or replace function public.create_organization(
  p_name     text,
  p_slug     text,
  p_country  text,
  p_currency text,
  p_timezone text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid         uuid := auth.uid();
  v_slug        text := lower(btrim(coalesce(p_slug, '')));
  v_problem     text;
  v_max_pending integer;
  v_org_id      uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  -- Only verified email addresses may create an organization.
  if not exists (
    select 1 from auth.users u where u.id = v_uid and u.email_confirmed_at is not null
  ) then
    raise exception 'email_not_verified' using errcode = 'P0001';
  end if;

  -- Stop one person from holding many unpaid slugs.
  select coalesce((s.value #>> '{}')::integer, 3) into v_max_pending
  from public.platform_settings s where s.key = 'max_pending_orgs_per_user';
  v_max_pending := coalesce(v_max_pending, 3);

  if (select count(*) from public.organizations o
      where o.created_by = v_uid and o.status = 'pending_setup') >= v_max_pending then
    raise exception 'too_many_pending_organizations' using errcode = 'P0001';
  end if;

  v_problem := public.slug_problem(v_slug);
  if v_problem is not null then
    raise exception 'slug_%', v_problem using errcode = 'P0001';
  end if;

  begin
    insert into public.organizations (name, slug, country, currency, timezone, created_by)
    values (btrim(p_name), v_slug, upper(btrim(p_country)), upper(btrim(p_currency)),
            btrim(p_timezone), v_uid)
    returning id into v_org_id;
  exception
    when unique_violation then
      raise exception 'slug_taken' using errcode = 'P0001';
    when check_violation then
      raise exception 'invalid_organization_details' using errcode = 'P0001';
  end;

  insert into public.memberships (organization_id, user_id, role)
  values (v_org_id, v_uid, 'owner');

  insert into public.site_settings (organization_id, hero_title)
  values (v_org_id, left(btrim(p_name), 160));

  perform public.write_audit(v_org_id, 'organization.created', 'organizations', v_org_id::text,
    jsonb_build_object('slug', v_slug));

  return v_org_id;
end;
$$;

revoke execute on function public.create_organization(text, text, text, text, text) from public, anon;
grant execute on function public.create_organization(text, text, text, text, text) to authenticated;

---------------------------------------------------------------------------
-- Team members
---------------------------------------------------------------------------

-- Members of the caller's organization, with their email addresses
-- (auth.users is not readable through the API).
create or replace function public.list_org_members(p_org uuid)
returns table (
  membership_id uuid,
  user_id       uuid,
  email         text,
  role          public.member_role,
  status        public.member_status,
  created_at    timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select m.id, m.user_id, u.email::text, m.role, m.status, m.created_at
  from public.memberships m
  join auth.users u on u.id = m.user_id
  where m.organization_id = p_org
    and (public.is_org_member(p_org) or public.is_super_admin())
  order by m.created_at;
$$;

revoke execute on function public.list_org_members(uuid) from public, anon;
grant execute on function public.list_org_members(uuid) to authenticated;

-- How many seats are in use (active members plus open invitations), and the
-- plan's limit (null = no limit or no plan yet).
create or replace function public.team_seat_limit(p_org uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select p.max_team_members
  from public.subscriptions s
  join public.plans p on p.id = s.plan_id
  where s.organization_id = p_org
    and s.status in ('incomplete', 'active', 'non_renewing', 'past_due')
  limit 1;
$$;

revoke execute on function public.team_seat_limit(uuid) from public, anon;
grant execute on function public.team_seat_limit(uuid) to authenticated;

-- Create an invitation. Owners may invite any role; managers may invite
-- staff only. Returns the raw token for the server to put in the email.
-- Only its sha256 hash is stored.
create or replace function public.create_invitation(
  p_org   uuid,
  p_email text,
  p_role  public.member_role
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid    uuid := auth.uid();
  v_role   public.member_role := public.org_role(p_org);
  v_email  text := lower(btrim(coalesce(p_email, '')));
  v_limit  integer;
  v_used   integer;
  v_token  text;
  v_status public.org_status;
begin
  if v_uid is null or v_role is null then
    raise exception 'not_allowed' using errcode = 'P0001';
  end if;
  if not (v_role = 'owner' or (v_role = 'manager' and p_role = 'staff')) then
    raise exception 'not_allowed' using errcode = 'P0001';
  end if;

  select o.status into v_status from public.organizations o where o.id = p_org;
  if v_status in ('suspended', 'cancelled') then
    raise exception 'organization_read_only' using errcode = 'P0001';
  end if;

  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_email) > 320 then
    raise exception 'invalid_email' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.memberships m join auth.users u on u.id = m.user_id
    where m.organization_id = p_org and m.status = 'active' and lower(u.email) = v_email
  ) then
    raise exception 'already_member' using errcode = 'P0001';
  end if;

  -- Replace any earlier open invitation to the same address.
  update public.invitations i set revoked_at = now()
  where i.organization_id = p_org and i.email = v_email
    and i.accepted_at is null and i.revoked_at is null;

  v_limit := public.team_seat_limit(p_org);
  if v_limit is not null then
    select
      (select count(*) from public.memberships m
        where m.organization_id = p_org and m.status = 'active')
      + (select count(*) from public.invitations i
        where i.organization_id = p_org and i.accepted_at is null
          and i.revoked_at is null and i.expires_at > now())
    into v_used;
    if v_used >= v_limit then
      raise exception 'team_limit_reached' using errcode = 'P0001';
    end if;
  end if;

  v_token := translate(encode(extensions.gen_random_bytes(32), 'base64'), '+/=', '-_');

  insert into public.invitations (organization_id, email, role, token_hash, invited_by, expires_at)
  values (p_org, v_email, p_role, extensions.digest(v_token, 'sha256'), v_uid,
          now() + interval '7 days');

  perform public.write_audit(p_org, 'member.invited', 'invitations', null,
    jsonb_build_object('email', v_email, 'role', p_role));

  return v_token;
end;
$$;

revoke execute on function public.create_invitation(uuid, text, public.member_role) from public, anon;
grant execute on function public.create_invitation(uuid, text, public.member_role) to authenticated;

-- Accept an invitation. The signed-in user's verified email must match the
-- invited address. Returns the organization id.
create or replace function public.accept_invitation(p_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid   uuid := auth.uid();
  v_email text;
  v_inv   public.invitations;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select lower(u.email) into v_email
  from auth.users u where u.id = v_uid and u.email_confirmed_at is not null;
  if v_email is null then
    raise exception 'email_not_verified' using errcode = 'P0001';
  end if;

  select * into v_inv from public.invitations i
  where i.token_hash = extensions.digest(coalesce(p_token, ''), 'sha256')
  for update;

  -- The same error for "no such invitation" and "not yours", so tokens
  -- cannot be probed.
  if v_inv.id is null or lower(v_inv.email::text) <> v_email then
    raise exception 'invitation_invalid' using errcode = 'P0001';
  end if;
  if v_inv.accepted_at is not null or v_inv.revoked_at is not null then
    raise exception 'invitation_used' using errcode = 'P0001';
  end if;
  if v_inv.expires_at <= now() then
    raise exception 'invitation_expired' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.organizations o
             where o.id = v_inv.organization_id and o.status in ('suspended', 'cancelled')) then
    raise exception 'organization_read_only' using errcode = 'P0001';
  end if;

  insert into public.memberships (organization_id, user_id, role, invited_by)
  values (v_inv.organization_id, v_uid, v_inv.role, v_inv.invited_by)
  on conflict (organization_id, user_id) do update
    set role = excluded.role, status = 'active',
        deactivated_at = null, deactivated_by = null;

  update public.invitations set accepted_at = now(), accepted_by = v_uid where id = v_inv.id;

  perform public.write_audit(v_inv.organization_id, 'member.joined', 'memberships', v_uid::text,
    jsonb_build_object('role', v_inv.role, 'invitation_id', v_inv.id));

  return v_inv.organization_id;
end;
$$;

revoke execute on function public.accept_invitation(text) from public, anon;
grant execute on function public.accept_invitation(text) to authenticated;

create or replace function public.revoke_invitation(p_invitation_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inv public.invitations;
  v_role public.member_role;
begin
  select * into v_inv from public.invitations i where i.id = p_invitation_id;
  v_role := public.org_role(v_inv.organization_id);
  if v_inv.id is null or v_role is null
     or not (v_role = 'owner' or (v_role = 'manager' and v_inv.role = 'staff')) then
    raise exception 'not_allowed' using errcode = 'P0001';
  end if;

  update public.invitations set revoked_at = now()
  where id = v_inv.id and accepted_at is null and revoked_at is null;

  perform public.write_audit(v_inv.organization_id, 'member.invitation_revoked', 'invitations',
    v_inv.id::text, jsonb_build_object('email', v_inv.email));
end;
$$;

revoke execute on function public.revoke_invitation(uuid) from public, anon;
grant execute on function public.revoke_invitation(uuid) to authenticated;

-- Change a member's role. Owners only. The last-owner trigger prevents
-- leaving an organization without an owner.
create or replace function public.change_member_role(p_membership_id uuid, p_role public.member_role)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.memberships;
begin
  select * into v_m from public.memberships m where m.id = p_membership_id;
  if v_m.id is null or not public.is_org_owner(v_m.organization_id) then
    raise exception 'not_allowed' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.organizations o
             where o.id = v_m.organization_id and o.status in ('suspended', 'cancelled')) then
    raise exception 'organization_read_only' using errcode = 'P0001';
  end if;
  if v_m.role = p_role then
    return;
  end if;

  update public.memberships set role = p_role where id = v_m.id;

  perform public.write_audit(v_m.organization_id, 'member.role_changed', 'memberships',
    v_m.user_id::text, jsonb_build_object('from', v_m.role, 'to', p_role));
end;
$$;

revoke execute on function public.change_member_role(uuid, public.member_role) from public, anon;
grant execute on function public.change_member_role(uuid, public.member_role) to authenticated;

-- Deactivate or reactivate a member. Owners only.
create or replace function public.set_member_status(p_membership_id uuid, p_status public.member_status)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_m public.memberships;
  v_limit integer;
begin
  select * into v_m from public.memberships m where m.id = p_membership_id;
  if v_m.id is null or not public.is_org_owner(v_m.organization_id) then
    raise exception 'not_allowed' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.organizations o
             where o.id = v_m.organization_id and o.status in ('suspended', 'cancelled')) then
    raise exception 'organization_read_only' using errcode = 'P0001';
  end if;
  if v_m.status = p_status then
    return;
  end if;

  if p_status = 'active' then
    v_limit := public.team_seat_limit(v_m.organization_id);
    if v_limit is not null and (
      select count(*) from public.memberships m
      where m.organization_id = v_m.organization_id and m.status = 'active') >= v_limit then
      raise exception 'team_limit_reached' using errcode = 'P0001';
    end if;
    update public.memberships
      set status = 'active', deactivated_at = null, deactivated_by = null
      where id = v_m.id;
  else
    update public.memberships
      set status = 'deactivated', deactivated_at = now(), deactivated_by = auth.uid()
      where id = v_m.id;
  end if;

  perform public.write_audit(v_m.organization_id,
    case when p_status = 'active' then 'member.reactivated' else 'member.deactivated' end,
    'memberships', v_m.user_id::text, jsonb_build_object('role', v_m.role));
end;
$$;

revoke execute on function public.set_member_status(uuid, public.member_status) from public, anon;
grant execute on function public.set_member_status(uuid, public.member_status) to authenticated;

---------------------------------------------------------------------------
-- Lock down the internal helpers: no anonymous calls.
---------------------------------------------------------------------------

revoke execute on function public.org_role(uuid) from public, anon;
revoke execute on function public.is_org_member(uuid) from public, anon;
revoke execute on function public.is_org_manager(uuid) from public, anon;
revoke execute on function public.is_org_owner(uuid) from public, anon;
revoke execute on function public.org_is_writable(uuid) from public, anon;
revoke execute on function public.can_manage_org(uuid) from public, anon;
revoke execute on function public.can_work_in_org(uuid) from public, anon;
revoke execute on function public.is_super_admin() from public, anon;

grant execute on function public.org_role(uuid) to authenticated;
grant execute on function public.is_org_member(uuid) to authenticated;
grant execute on function public.is_org_manager(uuid) to authenticated;
grant execute on function public.is_org_owner(uuid) to authenticated;
grant execute on function public.org_is_writable(uuid) to authenticated;
grant execute on function public.can_manage_org(uuid) to authenticated;
grant execute on function public.can_work_in_org(uuid) to authenticated;
grant execute on function public.is_super_admin() to authenticated;
