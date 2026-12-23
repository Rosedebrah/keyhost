"use client";

import { useFormStatus } from "react-dom";
import { useTranslations } from "next-intl";
import type { ReactNode } from "react";
import type { FormState } from "@/lib/forms";

type InputProps = {
  name: string;
  label: string;
  type?: "text" | "email" | "password";
  autoComplete?: string;
  defaultValue?: string;
  required?: boolean;
  hint?: string;
  error?: string;
  minLength?: number;
  maxLength?: number;
  onChange?: (value: string) => void;
  value?: string;
};

export function Field({ name, label, type = "text", hint, error, onChange, value, ...rest }: InputProps) {
  const describedBy = [hint ? `${name}-hint` : null, error ? `${name}-error` : null].filter(Boolean).join(" ");
  return (
    <div className="space-y-1">
      <label htmlFor={name} className="block text-sm font-medium text-slate-800">
        {label}
      </label>
      <input
        id={name}
        name={name}
        type={type}
        aria-invalid={error ? true : undefined}
        aria-describedby={describedBy || undefined}
        className="block w-full rounded-lg border border-slate-300 px-3 py-2 text-base shadow-sm focus:border-teal-600 focus:outline-none focus:ring-2 focus:ring-teal-600/30 aria-invalid:border-red-500"
        {...(onChange ? { value: value ?? "", onChange: (e) => onChange(e.target.value) } : {})}
        {...rest}
      />
      {hint && (
        <p id={`${name}-hint`} className="text-sm text-slate-500">
          {hint}
        </p>
      )}
      {error && (
        <p id={`${name}-error`} className="text-sm text-red-600">
          {error}
        </p>
      )}
    </div>
  );
}

export function SubmitButton({ children }: { children: ReactNode }) {
  const { pending } = useFormStatus();
  const t = useTranslations("common");
  return (
    <button
      type="submit"
      disabled={pending}
      className="w-full rounded-lg bg-teal-700 px-4 py-2.5 font-medium text-white hover:bg-teal-800 focus:outline-none focus:ring-2 focus:ring-teal-600/40 disabled:opacity-60"
    >
      {pending ? t("working") : children}
    </button>
  );
}

/** The form-level error message, announced to screen readers. */
export function FormError({ state }: { state: FormState }) {
  const t = useTranslations("errors");
  if (state.status !== "error" || !state.error) return null;
  return (
    <p role="alert" className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">
      {t(state.error)}
    </p>
  );
}

/** Translates a field error key (validation.* or errors.*). */
export function useFieldError(state: FormState) {
  const tv = useTranslations("validation");
  const te = useTranslations("errors");
  return (field: string): string | undefined => {
    if (state.status !== "error") return undefined;
    const key = state.fieldErrors?.[field];
    if (!key) return undefined;
    if (key === "required" || key === "email" || key === "password" || key === "mismatch" || key === "name") {
      return tv(key);
    }
    return te(key);
  };
}

export function AuthCard({ title, intro, children }: { title: string; intro?: string; children: ReactNode }) {
  return (
    <main className="mx-auto flex min-h-dvh max-w-md flex-col justify-center px-4 py-12">
      <div className="rounded-2xl bg-white p-6 shadow-sm ring-1 ring-slate-200 sm:p-8">
        <h1 className="text-2xl font-semibold text-slate-900">{title}</h1>
        {intro && <p className="mt-2 text-slate-600">{intro}</p>}
        <div className="mt-6">{children}</div>
      </div>
    </main>
  );
}
