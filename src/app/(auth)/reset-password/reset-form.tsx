"use client";

import { useActionState } from "react";
import { useTranslations } from "next-intl";
import { Field, FormError, SubmitButton, useFieldError } from "@/components/form";
import { idleState } from "@/lib/forms";
import { resetPassword } from "./actions";

export function ResetForm() {
  const [state, action] = useActionState(resetPassword, idleState);
  const t = useTranslations("auth");
  const c = useTranslations("common");
  const err = useFieldError(state);

  return (
    <form action={action} className="space-y-4" noValidate>
      <FormError state={state} />
      <Field
        name="password"
        type="password"
        label={c("password")}
        autoComplete="new-password"
        required
        minLength={10}
        hint={t("passwordHint")}
        error={err("password")}
      />
      <Field
        name="confirmPassword"
        type="password"
        label={c("confirmPassword")}
        autoComplete="new-password"
        required
        error={err("confirmPassword")}
      />
      <SubmitButton>{t("resetSave")}</SubmitButton>
    </form>
  );
}
