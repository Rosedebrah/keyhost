"use client";

import Link from "next/link";
import { useActionState } from "react";
import { useTranslations } from "next-intl";
import { Field, FormError, SubmitButton, useFieldError } from "@/components/form";
import { idleState } from "@/lib/forms";
import { requestPasswordReset } from "./actions";

export function ForgotForm() {
  const [state, action] = useActionState(requestPasswordReset, idleState);
  const t = useTranslations("auth");
  const c = useTranslations("common");
  const err = useFieldError(state);

  if (state.status === "success") {
    return (
      <div role="status" className="space-y-4">
        <p className="text-slate-700">{t("forgotSent")}</p>
        <Link className="font-medium text-teal-700 underline" href="/sign-in">
          {c("backToSignIn")}
        </Link>
      </div>
    );
  }

  return (
    <form action={action} className="space-y-4" noValidate>
      <FormError state={state} />
      <Field name="email" type="email" label={c("email")} autoComplete="email" required error={err("email")} />
      <SubmitButton>{t("sendResetLink")}</SubmitButton>
    </form>
  );
}
