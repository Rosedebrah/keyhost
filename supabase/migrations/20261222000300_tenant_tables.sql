-- 0300: tenant content tables.
--
-- Every table has organization_id NOT NULL and a UNIQUE (organization_id, id).
-- Child tables reference their parent with a COMPOSITE foreign key
-- (organization_id, parent_id). The database therefore refuses any row that
-- links one tenant's data to another tenant's parent, whatever the app sends.
--
-- Storage path columns must start with the row's organization id.
-- Later phases add columns with new migrations; never edit this file.

---------------------------------------------------------------------------
-- Properties, units, rooms, inventory
---------------------------------------------------------------------------

create table if not exists public.properties (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  name            text not null check (char_length(btrim(name)) between 1 and 120),
  description     text check (char_length(description) <= 5000),
  address_line1   text,
  address_line2   text,
  city            text,
  region          text,
  country         char(2) check (country ~ '^[A-Z]{2}$'),
  latitude        numeric(9, 6) check (latitude between -90 and 90),
  longitude       numeric(9, 6) check (longitude between -180 and 180),
  is_published    boolean not null default false,
  sort_order      integer not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, id)
);

create table if not exists public.units (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  property_id     uuid not null,
  name            text not null check (char_length(btrim(name)) between 1 and 120),
  slug            text not null
    check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) <= 60),
  description     text check (char_length(description) <= 10000),
  max_guests      integer not null default 2 check (max_guests between 1 and 100),
  bedrooms        integer not null default 1 check (bedrooms between 0 and 100),
  bathrooms       numeric(4, 1) not null default 1 check (bathrooms between 0 and 100),
  amenities       text[] not null default '{}',
  house_rules     text check (char_length(house_rules) <= 10000),
  is_published    boolean not null default false,
  sort_order      integer not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, slug),
  foreign key (organization_id, property_id)
    references public.properties (organization_id, id) on delete cascade
);

create index if not exists units_property_idx on public.units (property_id);

create table if not exists public.rooms (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  unit_id         uuid not null,
  name            text not null check (char_length(btrim(name)) between 1 and 120),
  sort_order      integer not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, unit_id)
    references public.units (organization_id, id) on delete cascade
);

create index if not exists rooms_unit_idx on public.rooms (unit_id);

create table if not exists public.inventory_items (
  id                uuid primary key default gen_random_uuid(),
  organization_id   uuid not null references public.organizations (id) on delete cascade,
  room_id           uuid not null,
  name              text not null check (char_length(btrim(name)) between 1 and 120),
  quantity          integer not null default 1 check (quantity between 1 and 100000),
  replacement_value bigint not null default 0 check (replacement_value >= 0),
  photo_path        text check (photo_path is null or photo_path like organization_id::text || '/%'),
  notes             text check (char_length(notes) <= 2000),
  is_active         boolean not null default true,
  sort_order        integer not null default 0,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, room_id)
    references public.rooms (organization_id, id) on delete cascade
);

create index if not exists inventory_items_room_idx on public.inventory_items (room_id);

---------------------------------------------------------------------------
-- Guests and bookings
---------------------------------------------------------------------------

create table if not exists public.guests (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  full_name       text not null check (char_length(btrim(full_name)) between 1 and 160),
  email           extensions.citext check (char_length(email) <= 320),
  phone           text check (char_length(phone) <= 40),
  notes           text check (char_length(notes) <= 5000),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, id)
);

create index if not exists guests_org_email_idx on public.guests (organization_id, email);

create table if not exists public.bookings (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  unit_id         uuid not null,
  -- null for blocks imported from another platform's calendar
  guest_id        uuid,
  reference       text not null default upper(encode(extensions.gen_random_bytes(5), 'hex')),
  check_in        date not null,
  check_out       date not null,
  status          public.booking_status not null default 'requested',
  source          public.booking_source not null default 'direct',
  external_uid    text,
  adults          integer not null default 1 check (adults between 1 and 100),
  children        integer not null default 0 check (children between 0 and 100),
  guest_message   text check (char_length(guest_message) <= 5000),
  internal_notes  text check (char_length(internal_notes) <= 5000),
  confirmed_at    timestamptz,
  declined_at     timestamptz,
  cancelled_at    timestamptz,
  checked_in_at   timestamptz,
  checked_out_at  timestamptz,
  created_by      uuid references auth.users (id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, reference),
  check (check_out > check_in),
  check (check_out - check_in <= 365),
  foreign key (organization_id, unit_id)
    references public.units (organization_id, id) on delete cascade,
  foreign key (organization_id, guest_id)
    references public.guests (organization_id, id),
  -- Double-booking protection: two live bookings for the same unit can never
  -- overlap. Dates are half-open [check_in, check_out), so a guest checking
  -- out on the 5th and the next checking in on the 5th is allowed.
  constraint bookings_no_overlap exclude using gist (
    unit_id with =,
    daterange(check_in, check_out, '[)') with &&
  ) where (status in ('requested', 'confirmed', 'checked_in', 'checked_out'))
);

create index if not exists bookings_unit_dates_idx on public.bookings (unit_id, check_in);
create index if not exists bookings_org_status_idx on public.bookings (organization_id, status);
create unique index if not exists bookings_external_uid_key
  on public.bookings (unit_id, source, external_uid) where external_uid is not null;

-- Money for a booking lives in its own table so that row level security can
-- hide it from staff (they see bookings, not amounts). Written only by the
-- server, which calculates every amount.
create table if not exists public.booking_financials (
  booking_id           uuid primary key,
  organization_id      uuid not null references public.organizations (id) on delete cascade,
  currency             char(3) not null check (currency ~ '^[A-Z]{3}$'),
  nights               integer not null check (nights > 0),
  accommodation_amount bigint not null check (accommodation_amount >= 0),
  cleaning_fee         bigint not null default 0 check (cleaning_fee >= 0),
  discount_amount      bigint not null default 0 check (discount_amount >= 0),
  total_amount         bigint not null check (total_amount >= 0),
  deposit_amount       bigint not null default 0 check (deposit_amount >= 0),
  breakdown            jsonb not null default '{}'::jsonb,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  check (deposit_amount <= total_amount),
  foreign key (organization_id, booking_id)
    references public.bookings (organization_id, id) on delete cascade
);

create table if not exists public.payments (
  id                      uuid primary key default gen_random_uuid(),
  organization_id         uuid not null references public.organizations (id) on delete cascade,
  booking_id              uuid not null,
  kind                    public.payment_kind not null,
  method                  public.payment_method not null,
  status                  public.payment_status not null default 'pending',
  -- always positive; a refund is a separate row with kind = 'refund'
  amount                  bigint not null check (amount > 0),
  currency                char(3) not null check (currency ~ '^[A-Z]{3}$'),
  refund_of               uuid,
  paystack_reference      text unique,
  paystack_transaction_id bigint,
  received_at             timestamptz,
  notes                   text check (char_length(notes) <= 2000),
  recorded_by             uuid references auth.users (id) on delete set null,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  unique (organization_id, id),
  check ((kind = 'refund') = (refund_of is not null)),
  foreign key (organization_id, booking_id)
    references public.bookings (organization_id, id),
  foreign key (organization_id, refund_of)
    references public.payments (organization_id, id)
);

create index if not exists payments_booking_idx on public.payments (booking_id);

---------------------------------------------------------------------------
-- Inspections and damage
---------------------------------------------------------------------------

create table if not exists public.inspections (
  id                   uuid primary key default gen_random_uuid(),
  organization_id      uuid not null references public.organizations (id) on delete cascade,
  unit_id              uuid not null,
  booking_id           uuid,
  kind                 public.inspection_kind not null,
  status               public.inspection_status not null default 'draft',
  notes                text check (char_length(notes) <= 5000),
  guest_signed_name    text,
  guest_signature_path text
    check (guest_signature_path is null or guest_signature_path like organization_id::text || '/%'),
  staff_signed_name    text,
  staff_signature_path text
    check (staff_signature_path is null or staff_signature_path like organization_id::text || '/%'),
  started_by           uuid references auth.users (id) on delete set null,
  completed_by         uuid references auth.users (id) on delete set null,
  completed_at         timestamptz,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  unique (organization_id, id),
  check ((status = 'completed') = (completed_at is not null)),
  foreign key (organization_id, unit_id)
    references public.units (organization_id, id) on delete cascade,
  foreign key (organization_id, booking_id)
    references public.bookings (organization_id, id) on delete set null (booking_id)
);

create index if not exists inspections_booking_idx on public.inspections (booking_id);

create table if not exists public.inspection_items (
  id                uuid primary key default gen_random_uuid(),
  organization_id   uuid not null references public.organizations (id) on delete cascade,
  inspection_id     uuid not null,
  inventory_item_id uuid,
  -- snapshot of the inventory at inspection time
  room_name         text not null,
  item_name         text not null,
  expected_quantity integer not null check (expected_quantity >= 0),
  observed_quantity integer check (observed_quantity >= 0),
  condition         public.item_condition,
  notes             text check (char_length(notes) <= 2000),
  sort_order        integer not null default 0,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, inspection_id)
    references public.inspections (organization_id, id) on delete cascade,
  foreign key (organization_id, inventory_item_id)
    references public.inventory_items (organization_id, id) on delete set null (inventory_item_id)
);

create index if not exists inspection_items_inspection_idx on public.inspection_items (inspection_id);

create table if not exists public.inspection_photos (
  id                 uuid primary key default gen_random_uuid(),
  organization_id    uuid not null references public.organizations (id) on delete cascade,
  inspection_id      uuid not null,
  inspection_item_id uuid,
  storage_path       text not null check (storage_path like organization_id::text || '/%'),
  caption            text check (char_length(caption) <= 500),
  uploaded_by        uuid references auth.users (id) on delete set null,
  created_at         timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, inspection_id)
    references public.inspections (organization_id, id) on delete cascade,
  foreign key (organization_id, inspection_item_id)
    references public.inspection_items (organization_id, id) on delete set null (inspection_item_id)
);

create index if not exists inspection_photos_inspection_idx on public.inspection_photos (inspection_id);

create table if not exists public.damage_records (
  id                 uuid primary key default gen_random_uuid(),
  organization_id    uuid not null references public.organizations (id) on delete cascade,
  unit_id            uuid not null,
  booking_id         uuid,
  inspection_id      uuid,
  inspection_item_id uuid,
  inventory_item_id  uuid,
  description        text not null check (char_length(btrim(description)) between 1 and 2000),
  quantity           integer not null default 1 check (quantity > 0),
  estimated_cost     bigint not null default 0 check (estimated_cost >= 0),
  status             public.damage_status not null default 'open',
  decision_note      text check (char_length(decision_note) <= 2000),
  decided_by         uuid references auth.users (id) on delete set null,
  decided_at         timestamptz,
  charge_payment_id  uuid,
  created_by         uuid references auth.users (id) on delete set null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  unique (organization_id, id),
  check ((status = 'open') = (decided_at is null)),
  foreign key (organization_id, unit_id)
    references public.units (organization_id, id) on delete cascade,
  foreign key (organization_id, booking_id)
    references public.bookings (organization_id, id) on delete set null (booking_id),
  foreign key (organization_id, inspection_id)
    references public.inspections (organization_id, id) on delete set null (inspection_id),
  foreign key (organization_id, inspection_item_id)
    references public.inspection_items (organization_id, id) on delete set null (inspection_item_id),
  foreign key (organization_id, inventory_item_id)
    references public.inventory_items (organization_id, id) on delete set null (inventory_item_id),
  foreign key (organization_id, charge_payment_id)
    references public.payments (organization_id, id) on delete set null (charge_payment_id)
);

create index if not exists damage_records_booking_idx on public.damage_records (booking_id);

---------------------------------------------------------------------------
-- Calendar feeds and site settings
---------------------------------------------------------------------------

create table if not exists public.calendar_feeds (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  unit_id         uuid not null,
  direction       public.calendar_direction not null,
  platform        public.booking_source not null,
  name            text not null check (char_length(btrim(name)) between 1 and 120),
  -- import: the other platform's iCal URL (it contains their secret token)
  import_url      text check (import_url is null or import_url ~ '^https://'),
  -- export: our secret token, 43+ chars of base64url randomness
  export_token    text unique check (export_token is null or char_length(export_token) >= 32),
  is_active       boolean not null default true,
  last_synced_at  timestamptz,
  last_status     text,
  last_error      text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, id),
  check (
    (direction = 'import' and import_url is not null and export_token is null) or
    (direction = 'export' and export_token is not null and import_url is null)
  ),
  foreign key (organization_id, unit_id)
    references public.units (organization_id, id) on delete cascade
);

create index if not exists calendar_feeds_unit_idx on public.calendar_feeds (unit_id);

-- One row per organization: branding and public-site content.
create table if not exists public.site_settings (
  organization_id  uuid primary key references public.organizations (id) on delete cascade,
  logo_path        text check (logo_path is null or logo_path like organization_id::text || '/%'),
  hero_image_path  text check (hero_image_path is null or hero_image_path like organization_id::text || '/%'),
  primary_color    text not null default '#0f766e' check (primary_color ~ '^#[0-9a-fA-F]{6}$'),
  accent_color     text not null default '#f59e0b' check (accent_color ~ '^#[0-9a-fA-F]{6}$'),
  hero_title       text check (char_length(hero_title) <= 160),
  hero_subtitle    text check (char_length(hero_subtitle) <= 400),
  about            text check (char_length(about) <= 10000),
  contact_email    extensions.citext check (char_length(contact_email) <= 320),
  contact_phone    text check (char_length(contact_phone) <= 40),
  whatsapp_number  text check (char_length(whatsapp_number) <= 40),
  address          text check (char_length(address) <= 500),
  house_rules      text check (char_length(house_rules) <= 10000),
  faqs             jsonb not null default '[]'::jsonb check (jsonb_typeof(faqs) = 'array'),
  email_sender_name text check (char_length(email_sender_name) <= 80),
  email_reply_to   extensions.citext check (char_length(email_reply_to) <= 320),
  default_locale   text not null default 'en' check (default_locale ~ '^[a-z]{2}(-[A-Z]{2})?$'),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

---------------------------------------------------------------------------
-- updated_at triggers
---------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array[
    'organizations', 'properties', 'units', 'rooms', 'inventory_items', 'guests',
    'bookings', 'booking_financials', 'payments', 'inspections', 'inspection_items',
    'damage_records', 'calendar_feeds', 'site_settings'
  ] loop
    execute format('drop trigger if exists %1$I_set_updated_at on public.%1$I', t);
    execute format(
      'create trigger %1$I_set_updated_at before update on public.%1$I
         for each row execute function public.set_updated_at()', t);
  end loop;
end $$;
