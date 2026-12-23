"use server";

import { redirect } from "next/navigation";
import { toErrorCode } from "@/lib/db-errors";
import { fieldErrors, formValues, type FormState } from "@/lib/forms";
import { isValidSlugFormat, normalizeSlug } from "@/lib/slug";
import { createClient } from "@/lib/supabase/server";
import { createOrganizationSchema } from "@/lib/validation/organization";

const FIELDS = ["name", "slug", "country", "currency", "timezone"] as const;

export async function createOrganization(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = createOrganizationSchema.safeParse(formValues(formData, FIELDS));
  if (!parsed.success) {
    return {
      status: "error",
      fieldErrors: fieldErrors(parsed.error, (field) => {
        if (field === "slug") return "slug_invalid_format";
        if (field === "timezone") return "invalid_timezone";
        if (field === "name") return "name";
        return "required";
      }),
    };
  }

  const supabase = await createClient();
  // The database function checks the caller, the verified email, the slug and
  // the pending limit, creates the organization and makes the caller owner.
  const { error } = await supabase.rpc("create_organization", {
    p_name: parsed.data.name,
    p_slug: parsed.data.slug,
    p_country: parsed.data.country,
    p_currency: parsed.data.currency,
    p_timezone: parsed.data.timezone,
  });

  if (error) {
    const code = toErrorCode(error);
    if (code === "unexpected") console.error("create_organization_failed", { code: error.code });
    if (code.startsWith("slug_")) return { status: "error", fieldErrors: { slug: code } };
    return { status: "error", error: code };
  }

  redirect("/dashboard");
}

export type SlugCheck = { slug: string; problem: "invalid_format" | "reserved" | "taken" | null };

/** Live availability check for the slug field. */
export async function checkSlug(raw: string): Promise<SlugCheck> {
  const slug = normalizeSlug(String(raw ?? ""));
  if (!isValidSlugFormat(slug)) return { slug, problem: "invalid_format" };

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("slug_problem", { p_slug: slug });
  if (error) return { slug, problem: null }; // the final submit re-checks anyway
  return { slug, problem: (data as SlugCheck["problem"]) ?? null };
}
