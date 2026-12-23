"use server";

import { serverEnv } from "@/lib/env";
import { fieldErrors, formValues, type FormState } from "@/lib/forms";
import { createClient } from "@/lib/supabase/server";
import { forgotPasswordSchema } from "@/lib/validation/auth";

export async function requestPasswordReset(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = forgotPasswordSchema.safeParse(formValues(formData, ["email"]));
  if (!parsed.success) {
    return { status: "error", fieldErrors: fieldErrors(parsed.error, () => "email") };
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.resetPasswordForEmail(parsed.data.email, {
    redirectTo: `${serverEnv().NEXT_PUBLIC_APP_URL}/auth/confirm?next=/reset-password`,
  });
  if (error && error.code?.startsWith("over_")) {
    return { status: "error", error: "rate_limited" };
  }
  // Same answer whether or not the account exists.
  return { status: "success" };
}
