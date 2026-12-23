-- Double-booking protection lives in the database (GiST exclusion
-- constraint bookings_no_overlap). These tests run as postgres, so they
-- prove the rule holds even for server code using the service role.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', 'aaaaaaaa-0000-0000-0000-000000000001', 'authenticated',
        'authenticated', 'owner@test.local', '', now(), '{}', '{}', now(), now());

insert into public.organizations (id, name, slug, country, currency, timezone, status) values
  ('a0000000-0000-0000-0000-00000000000a', 'Org', 'org-bookings', 'KE', 'KES', 'Africa/Nairobi', 'active');
insert into public.memberships (organization_id, user_id, role) values
  ('a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001', 'owner');
insert into public.properties (id, organization_id, name) values
  ('a1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'Property');
insert into public.units (id, organization_id, property_id, name, slug) values
  ('a2000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'a1000000-0000-0000-0000-000000000001', 'Unit 1', 'unit-1'),
  ('a2000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-00000000000a', 'a1000000-0000-0000-0000-000000000001', 'Unit 2', 'unit-2');

select has_index('public', 'bookings', 'bookings_no_overlap', 'The exclusion constraint exists');

-- Base booking: 10 to 15 January (nights of the 10th..14th)
select lives_ok($$
  insert into public.bookings (id, organization_id, unit_id, check_in, check_out, status)
  values ('a6000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a',
          'a2000000-0000-0000-0000-000000000001', '2027-01-10', '2027-01-15', 'confirmed')
$$, 'A confirmed booking is accepted');

select throws_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-01-12', '2027-01-14', 'requested')
$$, '23P01', null, 'An overlapping request is refused');

select throws_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-01-05', '2027-01-11', 'confirmed')
$$, '23P01', null, 'A booking overlapping the first night is refused');

select throws_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-01-14', '2027-01-20', 'confirmed')
$$, '23P01', null, 'A booking overlapping the last night is refused');

select throws_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-01-01', '2027-01-31', 'confirmed')
$$, '23P01', null, 'A booking that surrounds another is refused');

select throws_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status, source, external_uid)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-01-12', '2027-01-13', 'confirmed', 'airbnb', 'uid-1@airbnb')
$$, '23P01', null, 'An imported calendar block cannot overlap either');

select lives_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-01-15', '2027-01-18', 'confirmed')
$$, 'Back-to-back stays are allowed (check-out day = next check-in day)');

select lives_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-01-05', '2027-01-10', 'confirmed')
$$, 'A stay ending on the check-in day of another is allowed');

select lives_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000002', '2027-01-10', '2027-01-15', 'confirmed')
$$, 'The same dates in a different unit are allowed');

select lives_ok($$
  insert into public.bookings (id, organization_id, unit_id, check_in, check_out, status)
  values ('a6000000-0000-0000-0000-000000000099', 'a0000000-0000-0000-0000-00000000000a',
          'a2000000-0000-0000-0000-000000000001', '2027-01-11', '2027-01-13', 'cancelled')
$$, 'Cancelled bookings do not block dates');

select lives_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000001', '2027-01-11', '2027-01-13', 'declined')
$$, 'Declined bookings do not block dates');

select throws_ok($$
  update public.bookings set status = 'confirmed' where id = 'a6000000-0000-0000-0000-000000000099'
$$, '23P01', null, 'Re-activating a cancelled booking over taken dates is refused');

select lives_ok($$
  update public.bookings set status = 'cancelled' where id = 'a6000000-0000-0000-0000-000000000001'
$$, 'Cancelling the original booking frees its dates');

select lives_ok($$
  update public.bookings set status = 'confirmed' where id = 'a6000000-0000-0000-0000-000000000099'
$$, 'The freed dates can then be booked');

select throws_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000002', '2027-02-10', '2027-02-10', 'confirmed')
$$, '23514', null, 'Check-out must be after check-in');

select throws_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000002', '2027-02-10', '2027-02-08', 'confirmed')
$$, '23514', null, 'Check-out before check-in is refused');

-- The same protection applies to a manager using the API.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
select throws_ok($$
  insert into public.bookings (organization_id, unit_id, check_in, check_out, status, source)
  values ('a0000000-0000-0000-0000-00000000000a', 'a2000000-0000-0000-0000-000000000002', '2027-01-12', '2027-01-13', 'confirmed', 'manual')
$$, '23P01', null, 'A manager cannot create an overlapping manual booking');

reset role;
select * from finish();
rollback;
