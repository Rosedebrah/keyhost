"use server";

import { serverEnv } from "@/lib/env";
import { authErrorCode, fieldErrors, formValues, type FormState } from "@/lib/forms";
import { createClient } from "@/lib/supabase/server";
import { signUpSchema } from "@/lib/validation/auth";

export async function signUp(_prev: FormState, formData: FormData): Promise<FormState> {
  const parsed = signUpSchema.safeParse(formValues(formData, ["email", "password", "confirmPassword"]));
  if (!parsed.success) {
    return {
      status: "error",
      fieldErrors: fieldErrors(parsed.error, (field, issue) =>
        field === "email" ? "email" : issue.message === "mismatch" ? "mismatch" : "password",
      ),
    };
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.signUp({
    email: parsed.data.email,
    password: parsed.data.password,
    options: { emailRedirectTo: `${serverEnv().NEXT_PUBLIC_APP_URL}/auth/confirm?next=/onboarding` },
  });

  // With email confirmation on, Supabase answers the same way whether or not
  // the address already has an account, so we never reveal which emails exist.
  if (error) {
    const code = authErrorCode(error.code);
    if (code === "unexpected") console.error("sign_up_failed", { code: error.code, status: error.status });
    return { status: "error", error: code };
  }
  return { status: "success" };
}
