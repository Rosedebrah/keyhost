You are a senior full-stack engineer. Build [PLATFORM_NAME], a multi-tenant SaaS where anyone can sign up, create an account and manage their own short-term rental properties (Airbnb-style), the way the O'Hawa Suites system does. Each customer (a "host") gets a private admin dashboard and a free public booking website on their own subdomain: slug.[PLATFORM_DOMAIN].

BEFORE WRITING ANY CODE
Ask me up to 8 short questions on anything that changes the architecture. Then give me a one-page plan and wait for my go-ahead. Do not ask about things already decided below.

DECISIONS ALREADY MADE
- Every host gets a free subdomain (slug.[PLATFORM_DOMAIN]). No custom domains in version 1, but design the host-to-organization lookup so they can be added later.
- Pricing: a one-time installation fee of [INSTALLATION_FEE], then a flat subscription of [MONTHLY_PRICE] per month or [YEARLY_PRICE] per year. Currency [CURRENCY]. Prices live in an editable settings table, never hard-coded.
- The platform earns the installation fee and subscriptions. It takes no commission on bookings unless I ask later.
- Docker for packaging and deployment, kept Kubernetes-ready for later.
- DNS is on Cloudflare.

STACK
Next.js (App Router, TypeScript, exact pinned version, output: "standalone"), Tailwind, Supabase (managed Postgres, Auth, Storage, RLS), Resend for email, Paystack for payments (card and M-Pesa). Ask before adding any other paid service.

TENANCY MODEL (the most important part)
- Tables: organizations, memberships (user_id, organization_id, role), properties, units, rooms, inventory_items, bookings, guests, payments, inspections, inspection_items, inspection_photos, damage_records, calendar_feeds, site_settings, plans, subscriptions, invoices, audit_log.
- EVERY tenant table has organization_id (not null). Never trust it from the client.
- Roles per organization: owner, manager, staff. A separate platform role "super_admin" for me.
- Row Level Security on every table. Helper SQL functions such as is_org_member(org_id) and is_org_manager(org_id). Policies use them. The service-role key is used only on the server, only after the code has verified the caller's membership.
- Storage paths start with the organization id, with matching storage policies.
- Write automated tests that prove tenant A can never read, write or guess tenant B's data (including photos, payments and calendar links).

ACCOUNTS AND ONBOARDING
- Sign up with email and password, email verification, password reset.
- After sign-up, create an organization: business name, slug, country, currency, timezone.
- Slugs are unique, lowercase, 3 to 30 characters, validated, with a reserved list blocked (www, app, admin, api, mail, support, status, billing, and similar).
- The organization stays in "pending setup" until the installation fee is paid. Then a guided setup: add a property, units, rooms and inventory, upload photos, connect calendars, set nightly rates.
- Invite team members by email with a role. Owners can deactivate members. Never allow removing the last owner.
- Public sign-up must not create staff access by itself. Access comes only from owning an organization or accepting an invite.

SUBDOMAIN SITES
- Wildcard DNS (*.[PLATFORM_DOMAIN]) and a wildcard TLS certificate, issued and renewed automatically.
- Middleware maps the host to the organization. Unknown or suspended subdomains show a friendly page, never another tenant's data.
- Public pages per tenant: home with hero and gallery, a page per unit with availability calendar, amenities, house rules, FAQs, location map, contact form.
- Each host controls branding: logo, colours, hero text, photos, contact details, house rules.
- Booking flow: request-to-book, or pay-at-booking when rates and Paystack are set up. The server calculates every amount. Show nights, total and deposit clearly.
- Fast, accessible, mobile first, SEO-friendly (metadata, a sitemap per tenant).

HOST DASHBOARD
- Bookings: requested, confirmed, checked in, checked out, cancelled, declined. Confirm or decline. Manual bookings. Guest notes.
- Double-booking is prevented IN THE DATABASE with a GiST exclusion constraint per unit on live bookings. Handle the error cleanly.
- Calendar sync: export an iCal feed per unit (secret token) and import feeds from Airbnb, Booking.com and Vrbo on a schedule, with clear conflict reporting. Use iCal only. Do not scrape or use unofficial APIs. Each platform's feed leaves out that platform's own bookings.
- Pricing: nightly rate, minimum stay, weekend and seasonal rates, cleaning fee, deposit.
- Guest payments: record online and manual payments, refunds, balances due. Idempotent webhook handling, signature verification, amounts verified server-side, automatic refund and alert if two guests pay for the same dates.
- Inspections: check-in and check-out checklists built from the unit's inventory, item condition, photos, guest and staff signatures, locked after completion, printable report and CSV.
- Inventory: items per room with quantity, replacement value and photo.
- Damage: automatic records from check-out, manual logging, per-booking history, charge or waive decisions.
- Reports: bookings, revenue, occupancy, inspections, damage, with date ranges and PDF and CSV downloads.
- Email notifications: new request, confirmation, payment received, refund, conflict needing attention. Per-organization sender name and reply-to.
- Roles: owners and managers see money and reports; staff do inspections and see bookings.

GUEST PAYMENTS PER HOST
Guests pay the host, not the platform. Recommend and implement the safest approach (Paystack subaccounts, or per-tenant keys stored encrypted). Never store raw secret keys in plain text. Never expose keys to the browser.

PLATFORM BILLING (the host pays the platform)
- Installation fee [INSTALLATION_FEE], one time, through Paystack. Super-admin can waive or discount it with a recorded reason.
- Subscription: a monthly plan [MONTHLY_PRICE] and a yearly plan [YEARLY_PRICE] (cheaper per month). Optional free trial of [TRIAL_DAYS] days, configurable, may be 0.
- Lifecycle: pending_setup, trial, active, past_due (grace period of [GRACE_DAYS] days, banner, email reminders), suspended (dashboard read-only, public site shows a polite notice, data kept), cancelled (data export available for 30 days before deletion).
- Paystack recurring billing with idempotent, signature-verified webhooks. Receipts and invoices by email.
- Host billing page: current plan, next charge date, switch monthly or yearly, update card, cancel, download invoices.
- Plan limits [MAX_PROPERTIES], [MAX_UNITS], [MAX_TEAM_MEMBERS], enforced in the server and the UI.

SUPER-ADMIN AREA (for me)
List and search organizations, status, revenue, usage. Suspend, reactivate, extend, comp or refund. Read-only support view with no impersonation. Audit log of every sensitive action. Platform settings page for prices, limits, reserved slugs and email templates.

DEPLOYMENT AND SECURITY
- Dockerfile: multi-stage build, minimal base image, runs as a non-root user, read-only filesystem where possible, no secrets in the image, a /api/health endpoint and a HEALTHCHECK.
- docker-compose.yml: app, Caddy (automatic HTTPS, wildcard certificate by Cloudflare DNS challenge), restart policies, resource limits, internal network, log rotation. Secrets come from environment files outside the repository or Docker secrets, never committed.
- Scheduled jobs (calendar sync, billing reminders, cleanup) run as separate containers or authenticated cron endpoints.
- CI/CD with GitHub Actions: type check, tests, build image, scan the image and dependencies for vulnerabilities, push to a registry, deploy with a rollback step.
- Operations: daily database backups to off-server storage with a documented restore test, uptime monitoring, error tracking, structured logs, security headers, rate limiting on public forms and payment endpoints, and a short incident runbook.
- Application security: server-side validation of all input, CSRF-safe server actions, no secrets in the client bundle, escape CSV cells against formula injection, audit-log role changes, refunds, deletions and exports.
- Kubernetes readiness: stateless app, all config via environment variables, readiness and liveness endpoints, graceful shutdown. A Helm chart (ingress, cert-manager wildcard certificates, horizontal autoscaler) is built only if I ask for it.

QUALITY
Strict TypeScript, consistent error handling, helpful empty states, plain friendly wording for non-technical hosts. Unit tests for pure logic (pricing, availability, settlement, billing lifecycle, iCal planning, report builders). SQL tests for RLS and the booking exclusion constraint. A final QA checklist I can follow by hand.

HOW TO WORK WITH ME
Build in phases. Stop after each so I can test:
 1. Schema, RLS, auth, organizations, memberships, tenant-isolation tests.
 2. Docker setup: Dockerfile, Compose, Caddy, health checks, local wildcard-subdomain development.
 3. Subdomain routing, onboarding, installation-fee checkout, billing lifecycle.
 4. Dashboard shell, properties, units, photos, inventory.
 5. Public tenant site and availability calendar.
 6. Bookings, pricing, double-booking protection.
 7. Guest payments, refunds, email notifications.
 8. Calendar sync (iCal export and import, including Vrbo).
 9. Inspections, damage, reports.
10. Super-admin, documentation, user manual, QA checklist, go-live checklist, backups and restore drill. Optional: Helm chart.

For each phase give me complete files with exact file paths, in a clearly ordered list. Do not zip. Tell me which migrations to run, in order, and which environment variables to set. Say clearly what is verified by tests and what can only be tested against live services (Paystack, Resend, Supabase, Cloudflare). Keep migrations idempotent where possible, and never edit an old migration: add a new one. Do not invent business details; mark anything I must supply (names, phone numbers, prices, legal text) as a clearly labelled placeholder.