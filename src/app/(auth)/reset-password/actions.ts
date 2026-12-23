"use server";

import { redirect } from "next/navigation";
import { authErrorCode, fieldErrors, formValues, type FormState } from "@/lib/forms";
import { createClient } from "@/lib/supabase/server";
import { resetPasswordSchema } from "@/lib/validation/auth";

// Reached through the recovery link, which signs the user in first
// (see /auth/confirm). The proxy sends signed-out visitors to sign-in.
export async function resetPassword(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = resetPasswordSchema.safeParse(formValues(formData, ["password", "confirmPassword"]));
  if (!parsed.success) {
    return {
      status: "error",
      fieldErrors: fieldErrors(parsed.error, (_field, issue) => (issue.message === "mismatch" ? "mismatch" : "password")),
    };
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.updateUser({ password: parsed.data.password });
  if (error) return { status: "error", error: authErrorCode(error.code) };

  redirect("/dashboard");
}
