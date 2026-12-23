"use client";

import Link from "next/link";
import { useActionState } from "react";
import { useTranslations } from "next-intl";
import { Field, FormError, SubmitButton, useFieldError } from "@/components/form";
import { idleState } from "@/lib/forms";
import { signUp } from "./actions";

export function SignUpForm({ next }: { next: string }) {
  const [state, action] = useActionState(signUp, idleState);
  const t = useTranslations("auth");
  const c = useTranslations("common");
  const err = useFieldError(state);

  if (state.status === "success") {
    return (
      <div role="status" className="space-y-2">
        <h2 className="text-lg font-semibold">{t("checkEmailTitle")}</h2>
        <p className="text-slate-600">{t("checkEmailBody")}</p>
      </div>
    );
  }

  return (
    <form action={action} className="space-y-4" noValidate>
      <FormError state={state} />
      <Field name="email" type="email" label={c("email")} autoComplete="email" required error={err("email")} />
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
      <SubmitButton>{c("signUp")}</SubmitButton>
      <p className="text-center text-sm text-slate-600">
        {t("haveAccount")}{" "}
        <Link className="font-medium text-teal-700 underline" href={`/sign-in?next=${encodeURIComponent(next)}`}>
          {c("signIn")}
        </Link>
      </p>
    </form>
  );
}
