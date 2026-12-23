-- 0800: default platform data. Safe to re-run: existing rows are kept, so
-- values already edited by the super-admin are never overwritten.


insert into public.reserved_slugs (slug, reason) values
  ('www', 'system'), ('app', 'system'), ('admin', 'system'), ('api', 'system'),
  ('mail', 'system'), ('email', 'system'), ('smtp', 'system'), ('imap', 'system'),
  ('pop', 'system'), ('mx', 'system'), ('ns1', 'system'), ('ns2', 'system'),
  ('ftp', 'system'), ('sftp', 'system'), ('ssh', 'system'), ('vpn', 'system'),
  ('support', 'system'), ('help', 'system'), ('docs', 'system'), ('status', 'system'),
  ('billing', 'system'), ('pay', 'system'), ('payments', 'system'), ('checkout', 'system'),
  ('invoice', 'system'), ('invoices', 'system'), ('account', 'system'), ('accounts', 'system'),
  ('login', 'system'), ('logout', 'system'), ('signin', 'system'), ('signup', 'system'),
  ('register', 'system'), ('auth', 'system'), ('oauth', 'system'), ('sso', 'system'),
  ('dashboard', 'system'), ('console', 'system'), ('portal', 'system'), ('manage', 'system'),
  ('superadmin', 'system'), ('root', 'system'), ('system', 'system'), ('internal', 'system'),
  ('static', 'system'), ('assets', 'system'), ('cdn', 'system'), ('media', 'system'),
  ('images', 'system'), ('img', 'system'), ('files', 'system'), ('storage', 'system'),
  ('blog', 'system'), ('news', 'system'), ('about', 'system'), ('contact', 'system'),
  ('legal', 'system'), ('terms', 'system'), ('privacy', 'system'), ('security', 'system'),
  ('webhook', 'system'), ('webhooks', 'system'), ('cron', 'system'), ('health', 'system'),
  ('dev', 'system'), ('test', 'system'), ('staging', 'system'), ('demo', 'system'),
  ('beta', 'system'), ('preview', 'system'), ('localhost', 'system'), ('host', 'system'),
  ('hosts', 'system'), ('booking', 'system'), ('bookings', 'system'), ('calendar', 'system'),
  ('ical', 'system'), ('feeds', 'system'), ('owner', 'system'), ('owners', 'system'),
  ('team', 'system'), ('staff', 'system'), ('official', 'system'), ('paystack', 'brand'),
  ('mpesa', 'brand'), ('airbnb', 'brand'), ('vrbo', 'brand'), ('bookingcom', 'brand')
on conflict (slug) do nothing;

insert into public.platform_settings (key, value, description) values
  ('installation_fee',
    jsonb_build_object('amount', null, 'currency', 'KES'),
    'One-time installation fee in minor units (cents). PLACEHOLDER [INSTALLATION_FEE]: must be set before launch.'),
  ('trial_days', 'null'::jsonb,
    'Free trial length in days after setup, 0 for none. PLACEHOLDER [TRIAL_DAYS].'),
  ('grace_days', 'null'::jsonb,
    'Days an organization stays past_due before suspension. PLACEHOLDER [GRACE_DAYS].'),
  ('cancelled_data_retention_days', '30'::jsonb,
    'Days a cancelled organization can still export data before deletion.'),
  ('max_pending_orgs_per_user', '3'::jsonb,
    'How many unpaid (pending setup) organizations one person may hold.')
on conflict (key) do nothing;

-- Placeholder plans: inactive, amount 0. Set the real amount, limits and
-- Paystack plan code, then set is_active = true.
insert into public.plans (code, name, billing_interval, amount, currency, is_active, sort_order)
values
  ('monthly', '[MONTHLY_PLAN_NAME]', 'month', 0, 'KES', false, 1),
  ('yearly',  '[YEARLY_PLAN_NAME]',  'year',  0, 'KES', false, 2)
on conflict (code) do nothing;
