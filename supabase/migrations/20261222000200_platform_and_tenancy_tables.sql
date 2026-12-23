-- 0200: platform tables (no tenant) and the core tenancy tables.
-- Money is always stored as bigint in minor units (cents) plus a currency code.

---------------------------------------------------------------------------
-- Platform-level tables (not owned by a tenant)
---------------------------------------------------------------------------

-- Super-admins of the whole platform. Rows are added by hand with SQL
-- (see README), never through the app.
create table if not exists public.platform_admins (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.reserved_slugs (
  slug       text primary key check (slug = lower(slug)),
  reason     text,
  created_at timestamptz not null default now()
);

-- Editable platform settings (installation fee, grace days, ...).
-- Values are JSON so the super-admin page can edit them without migrations.
create table if not exists public.platform_settings (
  key         text primary key check (key ~ '^[a-z][a-z0-9_]{1,60}$'),
  value       jsonb not null,
  description text,
  updated_at  timestamptz not null default now(),
  updated_by  uuid references auth.users (id) on delete set null
);

create table if not exists public.plans (
  id                 uuid primary key default gen_random_uuid(),
  code               text not null unique check (code ~ '^[a-z0-9_]{2,40}$'),
  name               text not null check (char_length(btrim(name)) between 1 and 80),
  billing_interval   public.billing_interval not null,
  amount             bigint not null default 0 check (amount >= 0),
  currency           char(3) not null check (currency ~ '^[A-Z]{3}$'),
  trial_days         integer not null default 0 check (trial_days between 0 and 365),
  -- null means "no limit"
  max_properties     integer check (max_properties > 0),
  max_units          integer check (max_units > 0),
  max_team_members   integer check (max_team_members > 0),
  paystack_plan_code text unique,
  is_active          boolean not null default false,
  sort_order         integer not null default 0,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

drop trigger if exists plans_set_updated_at on public.plans;
create trigger plans_set_updated_at before update on public.plans
  for each row execute function public.set_updated_at();

---------------------------------------------------------------------------
-- Organizations (the tenants)
---------------------------------------------------------------------------

create table if not exists public.organizations (
  id                    uuid primary key default gen_random_uuid(),
  name                  text not null check (char_length(btrim(name)) between 2 and 120),
  -- 3 to 30 chars, lowercase letters, digits and single hyphens,
  -- must start and end with a letter or digit.
  slug                  text not null
    check (slug ~ '^[a-z0-9][a-z0-9-]{1,28}[a-z0-9]$' and slug !~ '--'),
  country               char(2) not null check (country ~ '^[A-Z]{2}$'),
  currency              char(3) not null check (currency ~ '^[A-Z]{3}$'),
  timezone              text not null,
  status                public.org_status not null default 'pending_setup',
  status_changed_at     timestamptz not null default now(),
  installation_paid_at  timestamptz,
  trial_ends_at         timestamptz,
  grace_ends_at         timestamptz,
  suspended_at          timestamptz,
  cancelled_at          timestamptz,
  data_deletion_due_at  timestamptz,
  created_by            uuid references auth.users (id) on delete set null,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

create unique index if not exists organizations_slug_key on public.organizations (slug);
create index if not exists organizations_created_by_idx on public.organizations (created_by);
create index if not exists organizations_status_idx on public.organizations (status);

-- Hostname -> organization lookup. In version 1 subdomains are resolved
-- from organizations.slug; this table is where custom domains go later,
-- so routing code checks it as well and no redesign is needed.
create table if not exists public.organization_domains (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  hostname        text not null unique
    check (hostname = lower(hostname) and hostname ~ '^[a-z0-9]([a-z0-9.-]{0,251}[a-z0-9])?$'),
  is_primary      boolean not null default false,
  verified_at     timestamptz,
  created_at      timestamptz not null default now()
);

create index if not exists organization_domains_org_idx on public.organization_domains (organization_id);

create table if not exists public.memberships (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  user_id         uuid not null references auth.users (id) on delete cascade,
  role            public.member_role not null,
  status          public.member_status not null default 'active',
  invited_by      uuid references auth.users (id) on delete set null,
  deactivated_at  timestamptz,
  deactivated_by  uuid references auth.users (id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, user_id)
);

create index if not exists memberships_user_active_idx
  on public.memberships (user_id, organization_id) where status = 'active';

drop trigger if exists memberships_set_updated_at on public.memberships;
create trigger memberships_set_updated_at before update on public.memberships
  for each row execute function public.set_updated_at();

create table if not exists public.invitations (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  email           extensions.citext not null check (char_length(email) between 3 and 320),
  role            public.member_role not null,
  -- sha256 of the token; the raw token only ever exists in the email link.
  token_hash      bytea not null unique,
  invited_by      uuid references auth.users (id) on delete set null,
  expires_at      timestamptz not null,
  accepted_at     timestamptz,
  accepted_by     uuid references auth.users (id) on delete set null,
  revoked_at      timestamptz,
  created_at      timestamptz not null default now()
);

create unique index if not exists invitations_one_pending_per_email
  on public.invitations (organization_id, email)
  where accepted_at is null and revoked_at is null;

---------------------------------------------------------------------------
-- Platform billing (the host pays the platform)
---------------------------------------------------------------------------

create table if not exists public.subscriptions (
  id                         uuid primary key default gen_random_uuid(),
  organization_id            uuid not null references public.organizations (id) on delete cascade,
  plan_id                    uuid not null references public.plans (id),
  status                     public.subscription_status not null default 'incomplete',
  current_period_start       timestamptz,
  current_period_end         timestamptz,
  cancel_at_period_end       boolean not null default false,
  paystack_customer_code     text,
  paystack_subscription_code text unique,
  created_at                 timestamptz not null default now(),
  updated_at                 timestamptz not null default now()
);

create unique index if not exists subscriptions_one_live_per_org
  on public.subscriptions (organization_id)
  where status in ('incomplete', 'active', 'non_renewing', 'past_due');

drop trigger if exists subscriptions_set_updated_at on public.subscriptions;
create trigger subscriptions_set_updated_at before update on public.subscriptions
  for each row execute function public.set_updated_at();

create sequence if not exists public.invoice_number_seq;

create table if not exists public.invoices (
  id                 uuid primary key default gen_random_uuid(),
  organization_id    uuid not null references public.organizations (id) on delete cascade,
  number             text not null unique
    default ('INV-' || lpad(nextval('public.invoice_number_seq')::text, 6, '0')),
  kind               public.invoice_kind not null,
  status             public.invoice_status not null default 'open',
  subscription_id    uuid references public.subscriptions (id) on delete set null,
  amount             bigint not null check (amount >= 0),
  discount_amount    bigint not null default 0 check (discount_amount >= 0),
  currency           char(3) not null check (currency ~ '^[A-Z]{3}$'),
  description        text,
  period_start       timestamptz,
  period_end         timestamptz,
  paystack_reference text unique,
  adjustment_reason  text,
  issued_at          timestamptz not null default now(),
  paid_at            timestamptz,
  pdf_path           text,
  created_by         uuid references auth.users (id) on delete set null,
  check (discount_amount <= amount),
  check (status <> 'waived' or adjustment_reason is not null),
  check (pdf_path is null or pdf_path like organization_id::text || '/%')
);

create index if not exists invoices_org_idx on public.invoices (organization_id, issued_at desc);

---------------------------------------------------------------------------
-- Audit log and webhook inbox
---------------------------------------------------------------------------

-- organization_id is null for platform-level actions (for example a
-- super-admin changing a price). This is the one table where it may be null.
-- Rows are kept when an organization is deleted, so the trail survives.
create table if not exists public.audit_log (
  id              bigint generated always as identity primary key,
  organization_id uuid references public.organizations (id) on delete set null,
  actor_id        uuid references auth.users (id) on delete set null,
  action          text not null check (action ~ '^[a-z][a-z0-9_.]{2,80}$'),
  target_table    text,
  target_id       text,
  details         jsonb not null default '{}'::jsonb,
  created_at      timestamptz not null default now()
);

create index if not exists audit_log_org_idx on public.audit_log (organization_id, created_at desc);

-- Every incoming webhook is stored once. The unique key makes processing
-- idempotent: a repeated delivery hits the constraint and is skipped.
create table if not exists public.webhook_events (
  id              uuid primary key default gen_random_uuid(),
  provider        text not null check (provider in ('paystack')),
  event_id        text not null,
  event_type      text not null,
  organization_id uuid references public.organizations (id) on delete set null,
  payload         jsonb not null,
  received_at     timestamptz not null default now(),
  processed_at    timestamptz,
  attempts        integer not null default 0,
  last_error      text,
  unique (provider, event_id)
);
