-- 0500: row level security on every table.
--
-- Rules of thumb:
--   * Read:  any active member of the organization (or a super-admin, read-only).
--   * Money (payments, booking_financials, subscriptions, invoices,
--     calendar feeds with secret links): owners and managers only.
--   * Write: managers, and only while the organization is writable.
--     Staff may write inspections and damage records.
--   * Memberships, invitations and organizations are changed only through
--     the checked functions in migration 0600, never directly.
--   * Tables with no policy for an action deny that action.
-- Super-admins never get write policies: the server does those writes with
-- the service role after its own checks, and audits them.

---------------------------------------------------------------------------
-- Explicit table rights. Do not rely on Supabase's default grants (newer
-- projects may not expose new tables automatically). RLS below decides which
-- rows each role can actually touch.
---------------------------------------------------------------------------

grant usage on schema public to anon, authenticated, service_role;
grant select, insert, update, delete on all tables in schema public to authenticated, service_role;
grant usage, select on all sequences in schema public to authenticated, service_role;

---------------------------------------------------------------------------
-- Enable RLS everywhere and take away the anon role's table rights.
---------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array[
    'platform_admins', 'reserved_slugs', 'platform_settings', 'plans',
    'organizations', 'organization_domains', 'memberships', 'invitations',
    'subscriptions', 'invoices', 'audit_log', 'webhook_events',
    'properties', 'units', 'rooms', 'inventory_items', 'guests', 'bookings',
    'booking_financials', 'payments', 'inspections', 'inspection_items',
    'inspection_photos', 'damage_records', 'calendar_feeds', 'site_settings'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
  end loop;
end $$;

-- Only active plans are public (for the pricing page).
grant select on public.plans to anon;

-- Organizations: clients may only rename and change timezone; everything
-- else (status, slug, billing dates) is changed by the server.
revoke update on public.organizations from authenticated;
grant update (name, timezone) on public.organizations to authenticated;

-- The audit log is append-only and written only by security definer code.
revoke insert, update, delete on public.audit_log from authenticated;

---------------------------------------------------------------------------
-- Platform tables
---------------------------------------------------------------------------

drop policy if exists platform_admins_select on public.platform_admins;
create policy platform_admins_select on public.platform_admins
  for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_super_admin()));

drop policy if exists reserved_slugs_select on public.reserved_slugs;
create policy reserved_slugs_select on public.reserved_slugs
  for select to authenticated
  using ((select public.is_super_admin()));

drop policy if exists platform_settings_select on public.platform_settings;
create policy platform_settings_select on public.platform_settings
  for select to authenticated
  using ((select public.is_super_admin()));

drop policy if exists plans_select_public on public.plans;
create policy plans_select_public on public.plans
  for select to anon
  using (is_active);

drop policy if exists plans_select on public.plans;
create policy plans_select on public.plans
  for select to authenticated
  using (is_active or (select public.is_super_admin()));

-- webhook_events: RLS on, no policies. Only the service role touches it.

---------------------------------------------------------------------------
-- Tenancy tables
---------------------------------------------------------------------------

drop policy if exists organizations_select on public.organizations;
create policy organizations_select on public.organizations
  for select to authenticated
  using (public.is_org_member(id) or (select public.is_super_admin()));

drop policy if exists organizations_update on public.organizations;
create policy organizations_update on public.organizations
  for update to authenticated
  using (public.is_org_owner(id) and status not in ('suspended', 'cancelled'))
  with check (public.is_org_owner(id));

drop policy if exists organization_domains_select on public.organization_domains;
create policy organization_domains_select on public.organization_domains
  for select to authenticated
  using (public.is_org_member(organization_id) or (select public.is_super_admin()));

drop policy if exists memberships_select on public.memberships;
create policy memberships_select on public.memberships
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or public.is_org_member(organization_id)
    or (select public.is_super_admin())
  );

drop policy if exists invitations_select on public.invitations;
create policy invitations_select on public.invitations
  for select to authenticated
  using (public.is_org_manager(organization_id) or (select public.is_super_admin()));

drop policy if exists subscriptions_select on public.subscriptions;
create policy subscriptions_select on public.subscriptions
  for select to authenticated
  using (public.is_org_manager(organization_id) or (select public.is_super_admin()));

drop policy if exists invoices_select on public.invoices;
create policy invoices_select on public.invoices
  for select to authenticated
  using (public.is_org_manager(organization_id) or (select public.is_super_admin()));

drop policy if exists audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log
  for select to authenticated
  using (
    (organization_id is not null and public.is_org_owner(organization_id))
    or (select public.is_super_admin())
  );

---------------------------------------------------------------------------
-- Content managed by owners and managers, readable by all members:
-- properties, units, rooms, inventory_items, guests, bookings, site_settings
---------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array[
    'properties', 'units', 'rooms', 'inventory_items', 'guests', 'bookings', 'site_settings'
  ] loop
    execute format('drop policy if exists %1$I_select on public.%1$I', t);
    execute format(
      'create policy %1$I_select on public.%1$I for select to authenticated
         using (public.is_org_member(organization_id) or (select public.is_super_admin()))', t);

    execute format('drop policy if exists %1$I_update on public.%1$I', t);
    execute format(
      'create policy %1$I_update on public.%1$I for update to authenticated
         using (public.can_manage_org(organization_id))
         with check (public.can_manage_org(organization_id))', t);
  end loop;

  -- site_settings rows are created with the organization; no insert/delete.
  foreach t in array array[
    'properties', 'units', 'rooms', 'inventory_items', 'guests', 'bookings'
  ] loop
    execute format('drop policy if exists %1$I_insert on public.%1$I', t);
    execute format(
      'create policy %1$I_insert on public.%1$I for insert to authenticated
         with check (public.can_manage_org(organization_id))', t);
  end loop;

  -- Bookings are never deleted (they are cancelled or declined instead).
  foreach t in array array['properties', 'units', 'rooms', 'inventory_items', 'guests'] loop
    execute format('drop policy if exists %1$I_delete on public.%1$I', t);
    execute format(
      'create policy %1$I_delete on public.%1$I for delete to authenticated
         using (public.can_manage_org(organization_id))', t);
  end loop;
end $$;

---------------------------------------------------------------------------
-- Money and secrets: owners and managers only
---------------------------------------------------------------------------

-- booking_financials: read by managers, written only by the server.
drop policy if exists booking_financials_select on public.booking_financials;
create policy booking_financials_select on public.booking_financials
  for select to authenticated
  using (public.is_org_manager(organization_id) or (select public.is_super_admin()));

-- payments: read by managers. Managers may record manual (offline) payments
-- that are already received. Paystack payments and every refund go through
-- the server so that amounts are verified.
drop policy if exists payments_select on public.payments;
create policy payments_select on public.payments
  for select to authenticated
  using (public.is_org_manager(organization_id) or (select public.is_super_admin()));

drop policy if exists payments_insert_manual on public.payments;
create policy payments_insert_manual on public.payments
  for insert to authenticated
  with check (
    public.can_manage_org(organization_id)
    and method <> 'paystack'
    and kind <> 'refund'
    and status = 'succeeded'
    and paystack_reference is null
    and recorded_by = (select auth.uid())
  );

-- calendar_feeds hold secret links: managers only.
drop policy if exists calendar_feeds_select on public.calendar_feeds;
create policy calendar_feeds_select on public.calendar_feeds
  for select to authenticated
  using (public.is_org_manager(organization_id) or (select public.is_super_admin()));

drop policy if exists calendar_feeds_insert on public.calendar_feeds;
create policy calendar_feeds_insert on public.calendar_feeds
  for insert to authenticated
  with check (public.can_manage_org(organization_id));

drop policy if exists calendar_feeds_update on public.calendar_feeds;
create policy calendar_feeds_update on public.calendar_feeds
  for update to authenticated
  using (public.can_manage_org(organization_id))
  with check (public.can_manage_org(organization_id));

drop policy if exists calendar_feeds_delete on public.calendar_feeds;
create policy calendar_feeds_delete on public.calendar_feeds
  for delete to authenticated
  using (public.can_manage_org(organization_id));

---------------------------------------------------------------------------
-- Inspections and damage: all members (staff included) do the work.
-- Locking of completed inspections is enforced by triggers (0400).
---------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array['inspections', 'inspection_items', 'inspection_photos', 'damage_records'] loop
    execute format('drop policy if exists %1$I_select on public.%1$I', t);
    execute format(
      'create policy %1$I_select on public.%1$I for select to authenticated
         using (public.is_org_member(organization_id) or (select public.is_super_admin()))', t);

    execute format('drop policy if exists %1$I_insert on public.%1$I', t);
    execute format(
      'create policy %1$I_insert on public.%1$I for insert to authenticated
         with check (public.can_work_in_org(organization_id))', t);
  end loop;

  foreach t in array array['inspections', 'inspection_items'] loop
    execute format('drop policy if exists %1$I_update on public.%1$I', t);
    execute format(
      'create policy %1$I_update on public.%1$I for update to authenticated
         using (public.can_work_in_org(organization_id))
         with check (public.can_work_in_org(organization_id))', t);
  end loop;

  foreach t in array array['inspections', 'inspection_items', 'inspection_photos'] loop
    execute format('drop policy if exists %1$I_delete on public.%1$I', t);
    execute format(
      'create policy %1$I_delete on public.%1$I for delete to authenticated
         using (public.can_manage_org(organization_id))', t);
  end loop;
end $$;

-- Damage: staff log it; only managers decide (charge or waive) or delete.
drop policy if exists damage_records_update on public.damage_records;
create policy damage_records_update on public.damage_records
  for update to authenticated
  using (public.can_manage_org(organization_id))
  with check (public.can_manage_org(organization_id));

drop policy if exists damage_records_delete on public.damage_records;
create policy damage_records_delete on public.damage_records
  for delete to authenticated
  using (public.can_manage_org(organization_id));
