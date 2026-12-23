-- 0100: extensions and enum types.
-- Idempotent: safe to run more than once.

create extension if not exists pgcrypto   with schema extensions;
create extension if not exists citext     with schema extensions;
create extension if not exists btree_gist with schema extensions;

-- Creates an enum type only if it does not exist yet.
-- New values for an existing enum must be added in a new migration
-- with "alter type ... add value if not exists".
do $$
begin
  create type public.org_status as enum (
    'pending_setup', 'trial', 'active', 'past_due', 'suspended', 'cancelled');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.member_role as enum ('owner', 'manager', 'staff');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.member_status as enum ('active', 'deactivated');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.booking_status as enum (
    'requested', 'confirmed', 'checked_in', 'checked_out', 'cancelled', 'declined');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.booking_source as enum (
    'direct', 'manual', 'airbnb', 'booking_com', 'vrbo', 'ical_other');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.payment_kind as enum (
    'deposit', 'balance', 'full', 'damage', 'refund', 'other');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.payment_method as enum (
    'paystack', 'mpesa_manual', 'cash', 'bank_transfer', 'card_manual', 'other');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.payment_status as enum ('pending', 'succeeded', 'failed', 'cancelled');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.inspection_kind as enum ('check_in', 'check_out');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.inspection_status as enum ('draft', 'completed');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.item_condition as enum ('good', 'fair', 'damaged', 'missing');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.damage_status as enum ('open', 'charged', 'waived');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.calendar_direction as enum ('import', 'export');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.billing_interval as enum ('month', 'year');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.subscription_status as enum (
    'incomplete', 'active', 'non_renewing', 'past_due', 'cancelled');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.invoice_kind as enum ('installation', 'subscription');
exception when duplicate_object then null;
end $$;

do $$
begin
  create type public.invoice_status as enum ('open', 'paid', 'void', 'waived', 'refunded');
exception when duplicate_object then null;
end $$;

-- Generic updated_at trigger.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
