"use client";

import Link from "next/link";
import { useActionState } from "react";
import { useTranslations } from "next-intl";
import { Field, FormError, SubmitButton, useFieldError } from "@/components/form";
import { idleState } from "@/lib/forms";
import { signIn } from "./actions";

export function SignInForm({ next, linkInvalid }: { next: string; linkInvalid: boolean }) {
  const [state, action] = useActionState(signIn, idleState);
  const t = useTranslations("auth");
  const c = useTranslations("common");
  const err = useFieldError(state);

  return (
    <form action={action} className="space-y-4" noValidate>
      {linkInvalid && state.status === "idle" && (
        <p role="alert" className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-800">
          {t("linkInvalid")}
        </p>
      )}
      <FormError state={state} />
      <input type="hidden" name="next" value={next} />
      <Field name="email" type="email" label={c("email")} autoComplete="email" required error={err("email")} />
      <Field
        name="password"
        type="password"
        label={c("password")}
        autoComplete="current-password"
        required
        error={err("password")}
      />
      <SubmitButton>{c("signIn")}</SubmitButton>
      <div className="flex flex-col items-center gap-2 text-sm text-slate-600">
        <Link className="text-teal-700 underline" href="/forgot-password">
          {t("forgotPasswordLink")}
        </Link>
        <p>
          {t("noAccount")}{" "}
          <Link className="font-medium text-teal-700 underline" href={`/sign-up?next=${encodeURIComponent(next)}`}>
            {c("signUp")}
          </Link>
        </p>
      </div>
    </form>
  );
}
