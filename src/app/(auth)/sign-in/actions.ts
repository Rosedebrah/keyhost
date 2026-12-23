"use server";

import { redirect } from "next/navigation";
import { authErrorCode, fieldErrors, formValues, type FormState } from "@/lib/forms";
import { safeNextPath } from "@/lib/safe-redirect";
import { createClient } from "@/lib/supabase/server";
import { signInSchema } from "@/lib/validation/auth";

export async function signIn(_prev: FormState, formData: FormData): Promise<FormState> {
  const values = formValues(formData, ["email", "password", "next"]);
  const parsed = signInSchema.safeParse(values);
  if (!parsed.success) {
    return {
      status: "error",
      fieldErrors: fieldErrors(parsed.error, (field) => (field === "email" ? "email" : "required")),
    };
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithPassword(parsed.data);
  if (error) {
    // Unknown failures read as "wrong email or password" so nothing leaks.
    const code = authErrorCode(error.code);
    return { status: "error", error: code === "unexpected" ? "invalid_credentials" : code };
  }

  redirect(safeNextPath(values.next));
}
