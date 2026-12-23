import { z } from "zod";
import { isValidSlugFormat, normalizeSlug } from "@/lib/slug";

/**
 * Countries and currencies offered at sign-up. Guest payments go through
 * Paystack Kenya subaccounts, which settle in KES, so version 1 is Kenya only.
 * Add entries here (and test payments) before opening other markets.
 */
export const SUPPORTED_COUNTRIES = ["KE"] as const;
export const SUPPORTED_CURRENCIES = ["KES"] as const;
export const DEFAULT_TIMEZONE = "Africa/Nairobi";

export function isValidTimezone(tz: string): boolean {
  try {
    new Intl.DateTimeFormat("en", { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}

export const createOrganizationSchema = z.object({
  name: z.string().trim().min(2).max(120),
  slug: z
    .string()
    .transform(normalizeSlug)
    .refine(isValidSlugFormat, { message: "slug_invalid_format" }),
  country: z.enum(SUPPORTED_COUNTRIES),
  currency: z.enum(SUPPORTED_CURRENCIES),
  timezone: z.string().trim().refine(isValidTimezone, { message: "invalid_timezone" }),
});

export type CreateOrganizationInput = z.infer<typeof createOrganizationSchema>;
