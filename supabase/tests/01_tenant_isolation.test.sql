-- Tenant isolation: tenant B can never read, write or guess tenant A's data,
-- including photos, payments and calendar links. Also checks what staff,
-- deactivated members, super-admins and anonymous visitors can do.
--
-- Run with: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

---------------------------------------------------------------------------
-- Fixtures (as postgres, bypassing RLS)
---------------------------------------------------------------------------

insert into auth.users (instance_id, id, aud, role, email, encrypted_password,
                        email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                        created_at, updated_at)
values
  ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'owner-a@test.local',   '', now(), '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'staff-a@test.local',   '', now(), '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'ex-mgr-a@test.local',  '', now(), '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'bbbbbbbb-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'owner-b@test.local',   '', now(), '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'cccccccc-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'admin@test.local',     '', now(), '{}', '{}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', 'dddddddd-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'stranger@test.local',  '', now(), '{}', '{}', now(), now());

insert into public.platform_admins (user_id) values ('cccccccc-0000-0000-0000-000000000001');

insert into public.organizations (id, name, slug, country, currency, timezone, status, created_by) values
  ('a0000000-0000-0000-0000-00000000000a', 'Tenant A', 'tenant-a', 'KE', 'KES', 'Africa/Nairobi', 'active', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('b0000000-0000-0000-0000-00000000000b', 'Tenant B', 'tenant-b', 'KE', 'KES', 'Africa/Nairobi', 'active', 'bbbbbbbb-0000-0000-0000-000000000001');

insert into public.memberships (id, organization_id, user_id, role, status) values
  ('ae000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001', 'owner', 'active');
insert into public.memberships (organization_id, user_id, role, status) values
  ('a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000002', 'staff',   'active'),
  ('a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000003', 'manager', 'deactivated'),
  ('b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001', 'owner',   'active');

insert into public.site_settings (organization_id, hero_title, contact_phone) values
  ('a0000000-0000-0000-0000-00000000000a', 'A hero', '+254700000001'),
  ('b0000000-0000-0000-0000-00000000000b', 'B hero', '+254700000002');

insert into public.properties (id, organization_id, name) values
  ('a1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'A property'),
  ('b1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'B property');

insert into public.units (id, organization_id, property_id, name, slug) values
  ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a1000000-0000-0000-0000-000000000001', 'A unit', 'a-unit'),
  ('b2000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'b1000000-0000-0000-0000-000000000001', 'B unit', 'b-unit');

insert into public.rooms (id, organization_id, unit_id, name) values
  ('a3000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', 'A room'),
  ('b3000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'b2000000-0000-0000-0000-000000000001', 'B room');

insert into public.inventory_items (id, organization_id, room_id, name, replacement_value, photo_path) values
  ('a4000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a3000000-0000-0000-0000-000000000001', 'A kettle', 350000,
   'a0000000-0000-0000-0000-00000000000a/inventory/kettle.jpg');

insert into public.guests (id, organization_id, full_name, email) values
  ('a5000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'Guest of A', 'guest-a@test.local'),
  ('b5000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'Guest of B', 'guest-b@test.local');

insert into public.bookings (id, organization_id, unit_id, guest_id, check_in, check_out, status) values
  ('a6000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', 'a5000000-0000-0000-0000-000000000001', '2027-03-01', '2027-03-05', 'confirmed'),
  ('b6000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'b2000000-0000-0000-0000-000000000001', 'b5000000-0000-0000-0000-000000000001', '2027-03-01', '2027-03-05', 'confirmed');

insert into public.booking_financials (booking_id, organization_id, currency, nights, accommodation_amount, total_amount, deposit_amount) values
  ('a6000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'KES', 4, 2000000, 2000000, 600000);

insert into public.payments (id, organization_id, booking_id, kind, method, status, amount, currency, paystack_reference) values
  ('a7000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a6000000-0000-0000-0000-000000000001', 'deposit', 'paystack', 'succeeded', 600000, 'KES', 'ref-a-secret');

insert into public.inspections (id, organization_id, unit_id, booking_id, kind) values
  ('a8000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', 'a6000000-0000-0000-0000-000000000001', 'check_in');

insert into public.inspection_items (id, organization_id, inspection_id, inventory_item_id, room_name, item_name, expected_quantity) values
  ('a9000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a8000000-0000-0000-0000-000000000001', 'a4000000-0000-0000-0000-000000000001', 'A room', 'A kettle', 1);

insert into public.inspection_photos (id, organization_id, inspection_id, storage_path) values
  ('aa000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a8000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-00000000000a/inspections/a8000000/photo1.jpg');

insert into public.damage_records (id, organization_id, unit_id, booking_id, description, estimated_cost) values
  ('ab000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', 'a6000000-0000-0000-0000-000000000001', 'Cracked mug', 50000);

insert into public.calendar_feeds (id, organization_id, unit_id, direction, platform, name, export_token) values
  ('ac000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', 'export', 'direct', 'A export',
   'secret-export-token-of-tenant-a-0123456789abcdef');
insert into public.calendar_feeds (id, organization_id, unit_id, direction, platform, name, import_url) values
  ('ac000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', 'import', 'airbnb', 'A airbnb',
   'https://www.airbnb.com/calendar/ical/123.ics?s=secret-airbnb-token');

insert into public.subscriptions (organization_id, plan_id, status)
select 'a0000000-0000-0000-0000-00000000000a', p.id, 'active' from public.plans p where p.code = 'monthly';

insert into public.invoices (organization_id, kind, status, amount, currency) values
  ('a0000000-0000-0000-0000-00000000000a', 'installation', 'paid', 1000000, 'KES');

insert into public.invitations (organization_id, email, role, token_hash, expires_at) values
  ('a0000000-0000-0000-0000-00000000000a', 'new-staff@test.local', 'staff', extensions.digest('invite-token-a', 'sha256'), now() + interval '1 day');

insert into public.audit_log (organization_id, actor_id, action) values
  ('a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001', 'test.fixture');

insert into storage.objects (bucket_id, name) values
  ('private-media', 'a0000000-0000-0000-0000-00000000000a/inspections/a8000000/photo1.jpg'),
  ('public-media',  'a0000000-0000-0000-0000-00000000000a/gallery/front.jpg');

---------------------------------------------------------------------------
-- Tenant B (owner of another organization) looking at tenant A
---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- B still sees its own data (so the checks below are meaningful)
select is((select count(*)::int from public.organizations), 1, 'B sees exactly one organization (its own)');
select is((select count(*)::int from public.properties where organization_id = 'b0000000-0000-0000-0000-00000000000b'), 1, 'B sees its own property');
select is((select count(*)::int from public.bookings where organization_id = 'b0000000-0000-0000-0000-00000000000b'), 1, 'B sees its own booking');

-- Reads: nothing of A is visible, even when B knows the exact ids
select is((select count(*)::int from public.organizations where id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read org A');
select is((select count(*)::int from public.memberships where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A memberships');
select is((select count(*)::int from public.invitations where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A invitations');
select is((select count(*)::int from public.site_settings where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A site settings');
select is((select count(*)::int from public.properties where id = 'a1000000-0000-0000-0000-000000000001'), 0, 'B cannot read A property by id');
select is((select count(*)::int from public.units where id = 'a2000000-0000-0000-0000-000000000001'), 0, 'B cannot read A unit by id');
select is((select count(*)::int from public.rooms where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A rooms');
select is((select count(*)::int from public.inventory_items where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A inventory');
select is((select count(*)::int from public.guests where email = 'guest-a@test.local'), 0, 'B cannot find A guest by email');
select is((select count(*)::int from public.bookings where id = 'a6000000-0000-0000-0000-000000000001'), 0, 'B cannot read A booking by id');
select is((select count(*)::int from public.booking_financials where booking_id = 'a6000000-0000-0000-0000-000000000001'), 0, 'B cannot read A booking amounts');
select is((select count(*)::int from public.payments where paystack_reference = 'ref-a-secret'), 0, 'B cannot find A payment by reference');
select is((select count(*)::int from public.payments where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A payments');
select is((select count(*)::int from public.inspections where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A inspections');
select is((select count(*)::int from public.inspection_items where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A inspection items');
select is((select count(*)::int from public.inspection_photos where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A inspection photo rows');
select is((select count(*)::int from public.damage_records where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A damage records');
select is((select count(*)::int from public.calendar_feeds where export_token = 'secret-export-token-of-tenant-a-0123456789abcdef'), 0, 'B cannot find A calendar export link by token');
select is((select count(*)::int from public.calendar_feeds where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A calendar feeds (incl. Airbnb link)');
select is((select count(*)::int from public.subscriptions where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A subscription');
select is((select count(*)::int from public.invoices where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A invoices');
select is((select count(*)::int from public.audit_log where organization_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'B cannot read A audit log');
select is((select count(*)::int from public.webhook_events), 0, 'B cannot read webhook events');
select is((select count(*)::int from public.list_org_members('a0000000-0000-0000-0000-00000000000a')), 0, 'B cannot list A members (with emails)');

-- Storage: B cannot see, guess or upload into A's folders
select is((select count(*)::int from storage.objects where name like 'a0000000-0000-0000-0000-00000000000a/%'), 0, 'B cannot list or read A files');
select is((select count(*)::int from storage.objects
           where bucket_id = 'private-media'
             and name = 'a0000000-0000-0000-0000-00000000000a/inspections/a8000000/photo1.jpg'), 0,
          'B cannot read A inspection photo even with the exact path');
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values ('private-media', 'a0000000-0000-0000-0000-00000000000a/inspections/evil.jpg')$$,
  '42501', null, 'B cannot upload into A private folder');
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values ('public-media', 'a0000000-0000-0000-0000-00000000000a/gallery/evil.jpg')$$,
  '42501', null, 'B cannot upload into A public gallery');
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values ('private-media', 'not-a-uuid/evil.jpg')$$,
  '42501', null, 'Malformed storage paths are refused');

-- Writes: inserts into A are refused
select throws_ok(
  $$insert into public.properties (organization_id, name) values ('a0000000-0000-0000-0000-00000000000a', 'Hijack')$$,
  '42501', null, 'B cannot create a property in org A');
select throws_ok(
  $$insert into public.bookings (organization_id, unit_id, check_in, check_out) values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-05-01', '2027-05-03')$$,
  '42501', null, 'B cannot create a booking in org A');
select throws_ok(
  $$insert into public.payments (organization_id, booking_id, kind, method, status, amount, currency, recorded_by) values ('a0000000-0000-0000-0000-00000000000a', 'a6000000-0000-0000-0000-000000000001', 'balance', 'cash', 'succeeded', 100, 'KES', 'bbbbbbbb-0000-0000-0000-000000000001')$$,
  '42501', null, 'B cannot record a payment in org A');
select throws_ok(
  $$insert into public.memberships (organization_id, user_id, role) values ('a0000000-0000-0000-0000-00000000000a', 'bbbbbbbb-0000-0000-0000-000000000001', 'owner')$$,
  '42501', null, 'B cannot add itself to org A');
select throws_ok(
  $$insert into public.calendar_feeds (organization_id, unit_id, direction, platform, name, import_url) values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', 'import', 'vrbo', 'x', 'https://evil.example/x.ics')$$,
  '42501', null, 'B cannot add a calendar feed to A unit');

-- Writes: B's own rows cannot point at A's rows (composite foreign keys)
select throws_ok(
  $$insert into public.units (organization_id, property_id, name, slug) values ('b0000000-0000-0000-0000-00000000000b', 'a1000000-0000-0000-0000-000000000001', 'Sneaky', 'sneaky')$$,
  '23503', null, 'B cannot attach its unit to A property');
select throws_ok(
  $$insert into public.bookings (organization_id, unit_id, check_in, check_out) values ('b0000000-0000-0000-0000-00000000000b', 'a2000000-0000-0000-0000-000000000001', '2027-06-01', '2027-06-03')$$,
  '23503', null, 'B cannot book A unit from its own org');
select throws_ok(
  $$insert into public.bookings (organization_id, unit_id, guest_id, check_in, check_out) values ('b0000000-0000-0000-0000-00000000000b', 'b2000000-0000-0000-0000-000000000001', 'a5000000-0000-0000-0000-000000000001', '2027-06-01', '2027-06-03')$$,
  '23503', null, 'B cannot attach A guest to its booking');

-- Updates and deletes against A silently affect nothing
with u as (update public.properties set name = 'pwned' where id = 'a1000000-0000-0000-0000-000000000001' returning 1)
select is(count(*)::int, 0, 'B cannot rename A property') from u;
with u as (update public.bookings set status = 'cancelled' where id = 'a6000000-0000-0000-0000-000000000001' returning 1)
select is(count(*)::int, 0, 'B cannot cancel A booking') from u;
with u as (update public.site_settings set hero_title = 'pwned' where organization_id = 'a0000000-0000-0000-0000-00000000000a' returning 1)
select is(count(*)::int, 0, 'B cannot change A branding') from u;
with u as (update public.organizations set name = 'pwned' where id = 'a0000000-0000-0000-0000-00000000000a' returning 1)
select is(count(*)::int, 0, 'B cannot rename org A') from u;
with d as (delete from public.units where id = 'a2000000-0000-0000-0000-000000000001' returning 1)
select is(count(*)::int, 0, 'B cannot delete A unit') from d;
with d as (delete from public.inspection_photos where organization_id = 'a0000000-0000-0000-0000-00000000000a' returning 1)
select is(count(*)::int, 0, 'B cannot delete A inspection photos') from d;

-- Team functions refuse B
select throws_ok(
  $$select public.create_invitation('a0000000-0000-0000-0000-00000000000a', 'friend@test.local', 'owner')$$,
  'P0001', 'not_allowed', 'B cannot invite people into org A');
select throws_ok(
  $$select public.change_member_role('ae000000-0000-0000-0000-000000000001', 'staff')$$,
  'P0001', 'not_allowed', 'B cannot demote the owner of org A');
select throws_ok(
  $$select public.set_member_status('ae000000-0000-0000-0000-000000000001', 'deactivated')$$,
  'P0001', 'not_allowed', 'B cannot deactivate the owner of org A');

-- B cannot change its own status (billing is server-only)
select throws_ok(
  $$update public.organizations set status = 'active' where id = 'b0000000-0000-0000-0000-00000000000b'$$,
  '42501', null, 'Owners cannot change their own billing status');

---------------------------------------------------------------------------
-- A signed-up user with no organization sees nothing at all
---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"dddddddd-0000-0000-0000-000000000001","role":"authenticated"}', true);
select is((select count(*)::int from public.organizations), 0, 'A new sign-up has no organizations');
select is((select count(*)::int from public.memberships), 0, 'A new sign-up has no memberships (no staff access by itself)');
select is((select count(*)::int from public.properties), 0, 'A new sign-up sees no properties');

---------------------------------------------------------------------------
-- Staff of A: sees bookings and does inspections, but no money or secrets
---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
select is((select count(*)::int from public.bookings), 1, 'Staff sees A bookings');
select is((select count(*)::int from public.guests), 1, 'Staff sees A guests');
select is((select count(*)::int from public.inspections), 1, 'Staff sees A inspections');
select is((select count(*)::int from storage.objects where bucket_id = 'private-media'), 1, 'Staff sees A inspection photo file');
select is((select count(*)::int from public.booking_financials), 0, 'Staff cannot see booking amounts');
select is((select count(*)::int from public.payments), 0, 'Staff cannot see payments');
select is((select count(*)::int from public.calendar_feeds), 0, 'Staff cannot see calendar secret links');
select is((select count(*)::int from public.invoices), 0, 'Staff cannot see invoices');
select is((select count(*)::int from public.subscriptions), 0, 'Staff cannot see the subscription');
select is((select count(*)::int from public.invitations), 0, 'Staff cannot see invitations');
select is((select count(*)::int from public.audit_log), 0, 'Staff cannot see the audit log');
select throws_ok(
  $$insert into public.properties (organization_id, name) values ('a0000000-0000-0000-0000-00000000000a', 'Staff property')$$,
  '42501', null, 'Staff cannot create properties');
select lives_ok(
  $$insert into public.inspection_items (organization_id, inspection_id, room_name, item_name, expected_quantity) values ('a0000000-0000-0000-0000-00000000000a', 'a8000000-0000-0000-0000-000000000001', 'A room', 'Towel', 2)$$,
  'Staff can add inspection items');
with u as (update public.damage_records set status = 'waived', decided_at = now() where id = 'ab000000-0000-0000-0000-000000000001' returning 1)
select is(count(*)::int, 0, 'Staff cannot decide damage charges') from u;
select throws_ok(
  $$select public.create_invitation('a0000000-0000-0000-0000-00000000000a', 'friend@test.local', 'staff')$$,
  'P0001', 'not_allowed', 'Staff cannot invite people');

---------------------------------------------------------------------------
-- A deactivated member of A loses all access
---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000003","role":"authenticated"}', true);
select is((select count(*)::int from public.organizations), 0, 'Deactivated member cannot see the org');
select is((select count(*)::int from public.bookings), 0, 'Deactivated member cannot see bookings');
select is((select count(*)::int from storage.objects), 0, 'Deactivated member cannot see files');

---------------------------------------------------------------------------
-- Super-admin: reads everything, writes nothing directly
---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"cccccccc-0000-0000-0000-000000000001","role":"authenticated"}', true);
select is((select count(*)::int from public.organizations), 2, 'Super-admin sees both organizations');
select is((select count(*)::int from public.payments), 1, 'Super-admin sees payments (support view)');
select throws_ok(
  $$insert into public.properties (organization_id, name) values ('a0000000-0000-0000-0000-00000000000a', 'Admin property')$$,
  '42501', null, 'Super-admin cannot write tenant data through the API');
with u as (update public.bookings set status = 'cancelled' where id = 'a6000000-0000-0000-0000-000000000001' returning 1)
select is(count(*)::int, 0, 'Super-admin cannot change tenant bookings through the API') from u;

---------------------------------------------------------------------------
-- Anonymous visitors
---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"role":"anon"}', true);
set local role anon;
select throws_ok($$select 1 from public.properties$$, '42501', null, 'Anonymous cannot query properties');
select throws_ok($$select 1 from public.bookings$$, '42501', null, 'Anonymous cannot query bookings');
select throws_ok($$select 1 from public.calendar_feeds$$, '42501', null, 'Anonymous cannot query calendar feeds');
select throws_ok($$select 1 from public.payments$$, '42501', null, 'Anonymous cannot query payments');
select is((select count(*)::int from public.plans), 0, 'Anonymous sees only active plans (none yet)');
select throws_ok($$select public.create_organization('x', 'anon-org', 'KE', 'KES', 'Africa/Nairobi')$$, '42501', null, 'Anonymous cannot create organizations');

reset role;
select * from finish();
rollback;
