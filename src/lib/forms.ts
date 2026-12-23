import type { z } from "zod";
import type { ErrorCode } from "@/lib/db-errors";

/** Extra error codes that come from Supabase Auth rather than our database. */
export type AuthErrorCode = "invalid_credentials" | "email_not_confirmed" | "weak_password" | "rate_limited";

export type FormErrorCode = ErrorCode | AuthErrorCode;

/** Keys under "validation" in messages/*.json. */
export type ValidationKey = "required" | "email" | "password" | "mismatch" | "name";

export type FormState =
  | { status: "idle" }
  | { status: "success" }
  | { status: "error"; error?: FormErrorCode; fieldErrors?: Record<string, ValidationKey | FormErrorCode> };

export const idleState: FormState = { status: "idle" };

/** Reads plain string fields from a FormData (files and missing fields become ""). */
export function formValues<K extends string>(formData: FormData, keys: readonly K[]): Record<K, string> {
  const out = {} as Record<K, string>;
  for (const key of keys) {
    const value = formData.get(key);
    out[key] = typeof value === "string" ? value : "";
  }
  return out;
}

/**
 * Turns zod issues into one translated message key per field.
 * `pick` chooses the key for a field from its first issue.
 */
export function fieldErrors(
  error: z.ZodError,
  pick: (field: string, issue: z.core.$ZodIssue) => ValidationKey | FormErrorCode,
): Record<string, ValidationKey | FormErrorCode> {
  const out: Record<string, ValidationKey | FormErrorCode> = {};
  for (const issue of error.issues) {
    const field = String(issue.path[0] ?? "form");
    if (!(field in out)) out[field] = pick(field, issue);
  }
  return out;
}

/** Maps Supabase Auth error codes to our form error codes. */
export function authErrorCode(code: string | undefined): FormErrorCode {
  switch (code) {
    case "invalid_credentials":
      return "invalid_credentials";
    case "email_not_confirmed":
      return "email_not_confirmed";
    case "weak_password":
      return "weak_password";
    case "over_request_rate_limit":
    case "over_email_send_rate_limit":
      return "rate_limited";
    default:
      return "unexpected";
  }
}
