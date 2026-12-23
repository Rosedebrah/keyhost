# [PLATFORM_NAME]

A multi-tenant platform for short-term rental hosts. Each host gets a private dashboard and a free booking website at `slug.[PLATFORM_DOMAIN]`. The full specification is in [PROJECT_BRIEF.md](PROJECT_BRIEF.md).

Values in square brackets, such as `[PLATFORM_NAME]` and `[INSTALLATION_FEE]`, are **placeholders you must supply**. They are never invented in code.

**Status:** Phase 1 of 10. Covers the schema, row level security, sign-up and sign-in, organizations, memberships and tenant-isolation tests.

---

## What you need installed

| Tool | Version | Why |
|---|---|---|
| Node.js | 22 LTS or newer | runs the app and tests |
| Docker Desktop | current | the local Supabase stack runs in containers |
| Supabase CLI | installed with `npm install` (`npx supabase`) | local database, migrations, SQL tests |

## Run it locally

```bash
npm install
npx supabase start          # first run downloads images: a few minutes
npx supabase status         # prints the local URL and keys
cp .env.example .env.local  # then paste the keys into .env.local (see below)
npm run dev                 # http://localhost:3000
```

`npx supabase start` applies every migration and `supabase/seed.sql` to a fresh local database. To start again from scratch, run `npm run db:reset`.

Local emails (sign-up confirmation, password reset) are caught by Mailpit at **http://127.0.0.1:54324**, so nothing is really sent.

## Environment variables

| Variable | Where it is used | Local value |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | browser and server | `API URL` from `supabase status` (`http://127.0.0.1:54321`) |
| `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` | browser and server | `Publishable key` from `supabase status` |
| `NEXT_PUBLIC_APP_URL` | links in emails and redirects | `http://localhost:3000` |
| `SUPABASE_SECRET_KEY` | **server only**: bypasses RLS | `Secret key` from `supabase status` |

Never commit `.env.local`, which is ignored by git. Never give `SUPABASE_SECRET_KEY` a `NEXT_PUBLIC_` prefix.

## Migrations (run in this order)

`supabase db reset` (local) and `supabase db push` (production) run them in filename order:

1. `20261222000100_extensions_and_types.sql`: pgcrypto, citext, btree_gist; enum types
2. `20261222000200_platform_and_tenancy_tables.sql`: platform admins, reserved slugs, settings, plans, organizations, domains, memberships, invitations, subscriptions, invoices, audit log, webhook inbox
3. `20261222000300_tenant_tables.sql`: properties, units, rooms, inventory, guests, bookings (with the double-booking constraint), booking amounts, payments, inspections, damage, calendar feeds, site settings
4. `20261222000400_access_helpers_and_triggers.sql`: `is_org_member()`, `is_org_manager()` and the other helpers; slug, last-owner, inspection-lock and audit triggers
5. `20261222000500_row_level_security.sql`: RLS policies on every table
6. `20261222000600_organization_functions.sql`: `create_organization`, invitations, role changes, deactivation
7. `20261222000700_storage.sql`: `public-media` and `private-media` buckets and their policies
8. `20261222000800_default_platform_data.sql`: reserved slugs, placeholder settings and plans

Rules: an applied migration is never edited. Every change goes in a new file. Migrations use `if not exists`, `on conflict do nothing` and `drop policy if exists`, so most can be re-run safely.

## Tests

```bash
npm run typecheck          # strict TypeScript
npm test                   # unit tests (pure logic), no database needed
npm run db:test            # SQL tests (pgTAP): RLS, double booking, team rules; needs `supabase start`
npm run test:integration   # API tests through PostgREST + Storage; needs `supabase start` and .env.local
```

The integration tests create and delete users. They refuse to run against anything except `127.0.0.1` or `localhost`.

### What the tests prove

**SQL tests** ([`supabase/tests/`](supabase/tests/)):

- **Tenant isolation** (`01_tenant_isolation.test.sql`). Tenant B cannot read, find by id or reference, or change any of tenant A's tables. That includes payments, booking amounts, calendar export tokens, Airbnb import links, inspection photos (rows and files), invoices, the audit log and team emails.
  - B cannot upload into A's storage folders.
  - B cannot attach its own rows to A's property, unit or guest (blocked by composite foreign keys).
  - B cannot invite itself, change A's roles or change its own billing status.
  - Staff see bookings but no money or secret links.
  - Deactivated members see nothing.
  - Super-admins read everything but cannot write through the API.
  - Anonymous visitors are refused.
- **Double booking** (`02_booking_exclusion.test.sql`). Overlapping live bookings for one unit are refused by the database, including imported calendar blocks and manager-created bookings. Back-to-back stays are allowed, and cancelled or declined bookings free their dates.
- **Organizations and team** (`03_organizations_and_team.test.sql`):
  - Slugs: format, reserved list, uniqueness and lowercase storage.
  - Unverified emails cannot create an organization. One person can hold at most 3 unpaid organizations.
  - Pending and suspended organizations are read-only.
  - Invitations: the email must match, tokens are single-use, expire and are stored hashed. Managers can invite staff only.
  - The last owner can never be demoted, deactivated or deleted.
  - Completed inspections are locked.
  - The audit log is append-only, even for the service role.

**Integration tests** (`tests/integration/`). The same isolation checks, run through the real API the app uses. They also cover Storage downloads, signed URLs, listing, overwriting, deleting, and public URLs for private photos.

**Unit tests** (`src/**/*.test.ts`). Slug rules, safe redirects (no open redirects), error mapping (no database details leak to users), and form validation.

### What can only be tested against live services

- Real email delivery: confirmation and reset emails through Resend SMTP. Locally they go to Mailpit.
- The Supabase production project settings below.

## Make yourself super-admin

After signing up with your own email, run this in the Supabase SQL editor (production) or in `npx supabase db` / Studio at http://127.0.0.1:54323 (local):

```sql
insert into public.platform_admins (user_id)
select id from auth.users where email = 'YOUR_EMAIL_HERE';
```

## Set your prices (placeholders)

Migration 0800 creates inactive placeholder plans and empty settings. Before launch, set them with SQL. The super-admin settings page arrives in Phase 10.

```sql
-- amounts are in cents: 1,000.00 KES = 100000
update public.platform_settings set value = jsonb_build_object('amount', [INSTALLATION_FEE_CENTS], 'currency', 'KES')
  where key = 'installation_fee';
update public.platform_settings set value = '[TRIAL_DAYS]'::jsonb where key = 'trial_days';
update public.platform_settings set value = '[GRACE_DAYS]'::jsonb where key = 'grace_days';
update public.plans set name = '[MONTHLY_PLAN_NAME]', amount = [MONTHLY_PRICE_CENTS],
  max_properties = [MAX_PROPERTIES], max_units = [MAX_UNITS], max_team_members = [MAX_TEAM_MEMBERS]
  where code = 'monthly';
update public.plans set name = '[YEARLY_PLAN_NAME]', amount = [YEARLY_PRICE_CENTS],
  max_properties = [MAX_PROPERTIES], max_units = [MAX_UNITS], max_team_members = [MAX_TEAM_MEMBERS]
  where code = 'yearly';
-- set is_active = true only once the Paystack plan codes exist (Phase 3)
```

## Production Supabase setup (Phase 1 parts)

1. Create a project. Region: **Frankfurt (eu-central-1)**, the closest Supabase region to Kenya at the time of writing. Check the current list when you create it.
2. Link the project and push the migrations:
   ```bash
   npx supabase link --project-ref YOUR_PROJECT_REF
   npx supabase db push
   ```
3. Set up Authentication:
   - **Sign In / Providers**: Email on, "Confirm email" on, minimum password length 10, password requirements "lowercase, uppercase letters and digits".
   - **URL Configuration**: Site URL `https://app.[PLATFORM_DOMAIN]`, and add `https://app.[PLATFORM_DOMAIN]/**` to the Redirect URLs.
   - **Emails, then Templates**: paste the three templates from [`supabase/templates/`](supabase/templates/) (Confirm signup, Reset password, Change email address). They use `token_hash` links to `/auth/confirm`.
   - **Emails, then SMTP**: use Resend's SMTP settings, from address `[NO_REPLY_EMAIL]`. The built-in sender is for testing only and is heavily rate-limited.
4. Never put the secret key in the browser. It is used only by server code, after membership checks (see [`src/lib/supabase/admin.ts`](src/lib/supabase/admin.ts)).

## Security model in short

- Every tenant table has `organization_id NOT NULL`. The server never takes it from the browser as the truth: RLS checks it against the caller's membership on every query.
- Child rows reference parents by **composite foreign keys** `(organization_id, parent_id)`, so cross-tenant links are impossible at the database level.
- Roles are **owner**, **manager** and **staff**, plus a platform **super-admin** (read-only through the API).
- Writes are allowed only while the organization is `trial`, `active` or `past_due`. `pending_setup`, `suspended` and `cancelled` are read-only.
- Memberships and invitations change only through checked SQL functions. A public sign-up has no access to anything until it creates an organization or accepts an invitation.
- Money (payments, booking amounts, invoices) and calendar secret links are visible to owners and managers only.
- Storage paths start with the organization id. `private-media` (inspections, inventory, signatures, invoices) is readable only by members. `public-media` holds photos for the public site.
- `audit_log` is append-only. Organization creation, invitations, joins, role changes and deactivations are logged. Later phases add refunds, deletions and exports.

## Phase 1 manual check

1. `npm run dev`, open http://localhost:3000 and choose **Get started**.
2. Sign up with a weak password: you see a friendly error. Then sign up properly: you see "Check your email".
3. Open Mailpit (http://127.0.0.1:54324) and click the confirmation link. You land on **Set up your business**.
4. Type a business name and watch the website address fill in. Try `admin`: "reserved". Try `ab`: a format error.
5. Create the business. The dashboard shows it as "Waiting for setup payment", with you as Owner.
6. Sign out, then use **Forgot your password?**, follow the Mailpit link and set a new password.
7. Run `npm run db:test` and `npm run test:integration`. Everything should pass.
