/**
 * Error codes raised by the database functions (migration 0600) and by
 * Supabase Auth, mapped to translation keys under "errors" in messages/*.json.
 */
export const KNOWN_ERROR_CODES = [
  "not_authenticated",
  "email_not_verified",
  "too_many_pending_organizations",
  "slug_invalid_format",
  "slug_reserved",
  "slug_taken",
  "invalid_timezone",
  "invalid_organization_details",
  "not_allowed",
  "organization_read_only",
  "invalid_email",
  "already_member",
  "team_limit_reached",
  "invitation_invalid",
  "invitation_used",
  "invitation_expired",
  "last_owner",
  "booking_overlap",
  "unexpected",
] as const;

export type ErrorCode = (typeof KNOWN_ERROR_CODES)[number];

const known = new Set<string>(KNOWN_ERROR_CODES);

interface DbErrorLike {
  code?: string | null;
  message?: string | null;
}

/** Turns a PostgREST / Postgres error into one of the known codes. */
export function toErrorCode(error: DbErrorLike | null | undefined): ErrorCode {
  if (!error) return "unexpected";
  // Exclusion constraint violation: two live bookings overlap.
  if (error.code === "23P01") return "booking_overlap";
  // Unique violation on the organization slug (race between two sign-ups).
  if (error.code === "23505" && error.message?.includes("organizations_slug_key")) return "slug_taken";
  // Row level security refused the write.
  if (error.code === "42501") return "not_allowed";
  const message = (error.message ?? "").trim();
  if (known.has(message)) return message as ErrorCode;
  return "unexpected";
}
