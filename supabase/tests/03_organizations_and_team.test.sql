-- Organizations, slugs, onboarding status, invitations, roles, the
-- last-owner rule, inspection locking and the audit log.
--
-- Functions are called as postgres with request.jwt.claims set, so that
-- auth.uid() returns the chosen user; this lets us keep tokens in a temp table.
-- RLS checks switch to the authenticated role explicitly.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
  ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'owner@test.local',      '', now(),  '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'invitee@test.local',    '', now(),  '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'someone@test.local',    '', now(),  '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'unverified@test.local', '', null,   '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'manager@test.local',    '', now(),  '{}', '{}', now(), now());

create temp table t_org (id uuid);
create temp table t_token (label text primary key, token text);

---------------------------------------------------------------------------
-- Creating an organization
---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000004"}', true);
select throws_ok($$select public.create_organization('Unverified BnB', 'unverified-bnb', 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'email_not_verified', 'An unverified email cannot create an organization');

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001"}', true);

select throws_ok($$select public.create_organization('X', 'admin', 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'slug_reserved', 'Reserved slugs are refused');
select throws_ok($$select public.create_organization('X', 'ab', 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'slug_invalid_format', 'Slugs shorter than 3 characters are refused');
select throws_ok($$select public.create_organization('X', repeat('a', 31), 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'slug_invalid_format', 'Slugs longer than 30 characters are refused');
select throws_ok($$select public.create_organization('X', '-abc', 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'slug_invalid_format', 'Slugs cannot start with a hyphen');
select throws_ok($$select public.create_organization('X', 'ab--cd', 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'slug_invalid_format', 'Slugs cannot contain double hyphens');
select throws_ok($$select public.create_organization('X', 'my_place', 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'slug_invalid_format', 'Slugs cannot contain underscores');
select throws_ok($$select public.create_organization('X', 'good-slug', 'KE', 'KES', 'Mars/Olympus')$$,
  'P0001', 'invalid_timezone', 'Unknown timezones are refused');

insert into t_org select public.create_organization('Sunny Stays', 'Sunny-Stays', 'ke', 'kes', 'Africa/Nairobi');
-- Keep the id in a session setting: readable after switching roles.
select set_config('test.org_id', (select id::text from t_org), true);

select is((select slug from public.organizations where id = current_setting('test.org_id')::uuid), 'sunny-stays',
  'The slug is stored in lowercase');
select is((select country || currency from public.organizations where id = current_setting('test.org_id')::uuid), 'KEKES',
  'Country and currency are stored in uppercase');
select is((select status::text from public.organizations where id = current_setting('test.org_id')::uuid), 'pending_setup',
  'A new organization starts in pending setup');
select is((select role::text from public.memberships where organization_id = current_setting('test.org_id')::uuid
           and user_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'owner', 'The creator becomes the owner');
select is((select count(*)::int from public.site_settings where organization_id = current_setting('test.org_id')::uuid), 1,
  'Site settings are created with the organization');
select is((select count(*)::int from public.audit_log where organization_id = current_setting('test.org_id')::uuid
           and action = 'organization.created'), 1, 'Organization creation is audited');

select throws_ok($$select public.create_organization('Copycat', 'sunny-stays', 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'slug_taken', 'A slug can only be used once');

select is(public.slug_problem('Sunny-Stays'), 'taken', 'slug_problem reports taken slugs');
select is(public.slug_problem('www'), 'reserved', 'slug_problem reports reserved slugs');
select is(public.slug_problem('fresh-name'), null, 'slug_problem accepts a free slug');

-- Limit on unpaid organizations per person (default 3)
select lives_ok($$select public.create_organization('Two', 'pending-two', 'KE', 'KES', 'Africa/Nairobi')$$, 'Second pending org is fine');
select lives_ok($$select public.create_organization('Three', 'pending-three', 'KE', 'KES', 'Africa/Nairobi')$$, 'Third pending org is fine');
select throws_ok($$select public.create_organization('Four', 'pending-four', 'KE', 'KES', 'Africa/Nairobi')$$,
  'P0001', 'too_many_pending_organizations', 'A fourth unpaid organization is refused');

---------------------------------------------------------------------------
-- Pending setup and suspended organizations are read-only
---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
select throws_ok(
  format($$insert into public.properties (organization_id, name) values (%L, 'Too early')$$, current_setting('test.org_id')::uuid),
  '42501', null, 'No properties can be added before the installation fee is paid');
reset role;

update public.organizations set status = 'active' where id = current_setting('test.org_id')::uuid;

set local role authenticated;
select lives_ok(
  format($$insert into public.properties (organization_id, name) values (%L, 'Garden Cottage')$$, current_setting('test.org_id')::uuid),
  'An active organization can add properties');
reset role;

update public.organizations set status = 'suspended' where id = current_setting('test.org_id')::uuid;

set local role authenticated;
select is((select count(*)::int from public.properties where organization_id = current_setting('test.org_id')::uuid), 1,
  'A suspended organization can still read its data');
select throws_ok(
  format($$insert into public.properties (organization_id, name) values (%L, 'While suspended')$$, current_setting('test.org_id')::uuid),
  '42501', null, 'A suspended organization cannot add data');
with u as (update public.properties set name = 'Renamed' where organization_id = current_setting('test.org_id')::uuid returning 1)
select is(count(*)::int, 0, 'A suspended organization cannot change data') from u;
reset role;

update public.organizations set status = 'active' where id = current_setting('test.org_id')::uuid;

---------------------------------------------------------------------------
-- Invitations
---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001"}', true);
insert into t_token select 'staff', public.create_invitation(current_setting('test.org_id')::uuid, 'Invitee@Test.local', 'staff');
select is((select count(*)::int from public.invitations where organization_id = current_setting('test.org_id')::uuid
           and email = 'invitee@test.local' and accepted_at is null), 1, 'The owner can invite by email');
select is((select count(*)::int from public.invitations
           where token_hash = convert_to((select token from t_token where label = 'staff'), 'UTF8')), 0,
  'The raw token is not stored');
select throws_ok(
  format($$select public.create_invitation(%L, 'not-an-email', 'staff')$$, current_setting('test.org_id')::uuid),
  'P0001', 'invalid_email', 'Bad email addresses are refused');

-- Someone else cannot use the invitation
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000003"}', true);
select throws_ok(
  format($$select public.accept_invitation(%L)$$, (select token from t_token where label = 'staff')),
  'P0001', 'invitation_invalid', 'An invitation cannot be accepted by a different email address');
select throws_ok($$select public.accept_invitation('made-up-token')$$,
  'P0001', 'invitation_invalid', 'A guessed token is refused');

-- The invited person accepts
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002"}', true);
select is(public.accept_invitation((select token from t_token where label = 'staff')), current_setting('test.org_id')::uuid,
  'The invited person can accept');
select is((select role::text from public.memberships where organization_id = current_setting('test.org_id')::uuid
           and user_id = 'aaaaaaaa-0000-0000-0000-000000000002'), 'staff', 'They join with the invited role');
select throws_ok(
  format($$select public.accept_invitation(%L)$$, (select token from t_token where label = 'staff')),
  'P0001', 'invitation_used', 'An invitation works only once');
select throws_ok(
  format($$select public.create_invitation(%L, 'x@test.local', 'staff')$$, current_setting('test.org_id')::uuid),
  'P0001', 'not_allowed', 'Staff cannot invite');

-- Expired invitations
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001"}', true);
insert into t_token select 'manager', public.create_invitation(current_setting('test.org_id')::uuid, 'manager@test.local', 'manager');
update public.invitations set expires_at = now() - interval '1 minute' where email = 'manager@test.local';
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000005"}', true);
select throws_ok(
  format($$select public.accept_invitation(%L)$$, (select token from t_token where label = 'manager')),
  'P0001', 'invitation_expired', 'Expired invitations are refused');

-- Re-invite as manager and accept
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001"}', true);
insert into t_token select 'manager2', public.create_invitation(current_setting('test.org_id')::uuid, 'manager@test.local', 'manager');
select is((select count(*)::int from public.invitations where email = 'manager@test.local'
           and accepted_at is null and revoked_at is null), 1, 'Re-inviting replaces the earlier invitation');
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000005"}', true);
select lives_ok(
  format($$select public.accept_invitation(%L)$$, (select token from t_token where label = 'manager2')),
  'The manager accepts');

-- Managers may invite staff only, and may not change roles
select throws_ok(
  format($$select public.create_invitation(%L, 'boss@test.local', 'owner')$$, current_setting('test.org_id')::uuid),
  'P0001', 'not_allowed', 'Managers cannot invite owners');
select throws_ok(
  format($$select public.create_invitation(%L, 'boss@test.local', 'manager')$$, current_setting('test.org_id')::uuid),
  'P0001', 'not_allowed', 'Managers cannot invite managers');
select lives_ok(
  format($$select public.create_invitation(%L, 'helper@test.local', 'staff')$$, current_setting('test.org_id')::uuid),
  'Managers can invite staff');
select throws_ok(
  format($$select public.change_member_role(%L, 'owner')$$,
    (select id from public.memberships where user_id = 'aaaaaaaa-0000-0000-0000-000000000005')),
  'P0001', 'not_allowed', 'Managers cannot promote themselves');

---------------------------------------------------------------------------
-- Roles, deactivation and the last owner
---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001"}', true);

select throws_ok(
  format($$select public.change_member_role(%L, 'manager')$$,
    (select id from public.memberships where organization_id = current_setting('test.org_id')::uuid
     and user_id = 'aaaaaaaa-0000-0000-0000-000000000001')),
  'P0001', 'last_owner', 'The last owner cannot demote themselves');
select throws_ok(
  format($$select public.set_member_status(%L, 'deactivated')$$,
    (select id from public.memberships where organization_id = current_setting('test.org_id')::uuid
     and user_id = 'aaaaaaaa-0000-0000-0000-000000000001')),
  'P0001', 'last_owner', 'The last owner cannot be deactivated');
select throws_ok(
  format($$delete from public.memberships where organization_id = %L and user_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
    current_setting('test.org_id')::uuid),
  'P0001', 'last_owner', 'The last owner cannot be removed, even directly in the database');

-- Deactivate staff: they lose access immediately
select lives_ok(
  format($$select public.set_member_status(%L, 'deactivated')$$,
    (select id from public.memberships where user_id = 'aaaaaaaa-0000-0000-0000-000000000002')),
  'The owner can deactivate a staff member');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
select is((select count(*)::int from public.properties), 0, 'A deactivated member sees nothing');
reset role;

-- Promote the manager to owner; then the first owner may step down
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001"}', true);
select lives_ok(
  format($$select public.change_member_role(%L, 'owner')$$,
    (select id from public.memberships where user_id = 'aaaaaaaa-0000-0000-0000-000000000005')),
  'An owner can promote a manager to owner');
select lives_ok(
  format($$select public.change_member_role(%L, 'manager')$$,
    (select id from public.memberships where organization_id = current_setting('test.org_id')::uuid
     and user_id = 'aaaaaaaa-0000-0000-0000-000000000001')),
  'With two owners, one may step down');
select is((select count(*)::int from public.audit_log where organization_id = current_setting('test.org_id')::uuid
           and action = 'member.role_changed'), 2, 'Role changes are audited');
select is((select count(*)::int from public.audit_log where organization_id = current_setting('test.org_id')::uuid
           and action = 'member.deactivated'), 1, 'Deactivations are audited');

---------------------------------------------------------------------------
-- Completed inspections are locked
---------------------------------------------------------------------------

insert into public.units (id, organization_id, property_id, name, slug)
select 'a2000000-0000-0000-0000-000000000001', o.id, p.id, 'Cottage', 'cottage'
from t_org o join public.properties p on p.organization_id = o.id;

insert into public.inspections (id, organization_id, unit_id, kind)
select 'a8000000-0000-0000-0000-000000000001', id, 'a2000000-0000-0000-0000-000000000001', 'check_out' from t_org;
insert into public.inspection_items (organization_id, inspection_id, room_name, item_name, expected_quantity)
select id, 'a8000000-0000-0000-0000-000000000001', 'Kitchen', 'Kettle', 1 from t_org;
update public.inspections set status = 'completed', completed_at = now()
where id = 'a8000000-0000-0000-0000-000000000001';

select throws_ok($$update public.inspections set notes = 'changed later' where id = 'a8000000-0000-0000-0000-000000000001'$$,
  'P0001', 'inspection_locked', 'A completed inspection cannot be edited');
select throws_ok($$update public.inspection_items set condition = 'good' where inspection_id = 'a8000000-0000-0000-0000-000000000001'$$,
  'P0001', 'inspection_locked', 'Items of a completed inspection cannot be edited');
select throws_ok(
  format($$insert into public.inspection_items (organization_id, inspection_id, room_name, item_name, expected_quantity) values (%L, 'a8000000-0000-0000-0000-000000000001', 'Kitchen', 'Late', 1)$$, current_setting('test.org_id')::uuid),
  'P0001', 'inspection_locked', 'No items can be added to a completed inspection');
select throws_ok($$delete from public.inspections where id = 'a8000000-0000-0000-0000-000000000001'$$,
  'P0001', 'inspection_locked', 'A completed inspection cannot be deleted');

---------------------------------------------------------------------------
-- Audit log is append-only, even for the service role
---------------------------------------------------------------------------

set local role service_role;
select throws_ok($$update public.audit_log set action = 'tampered'$$,
  'P0001', 'audit_log_is_append_only', 'Audit entries cannot be changed');
select throws_ok($$delete from public.audit_log$$,
  'P0001', 'audit_log_is_append_only', 'Audit entries cannot be deleted');
reset role;

select * from finish();
rollback;
