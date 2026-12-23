"use client";

import { useActionState, useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import { Field, FormError, SubmitButton, useFieldError } from "@/components/form";
import { idleState } from "@/lib/forms";
import { suggestSlug } from "@/lib/slug";
import { checkSlug, createOrganization, type SlugCheck } from "./actions";

type Props = {
  countries: readonly string[];
  currencies: readonly string[];
  timezones: readonly string[];
  defaultTimezone: string;
  platformDomain: string;
};

const selectClass =
  "block w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-base shadow-sm focus:border-teal-600 focus:outline-none focus:ring-2 focus:ring-teal-600/30";

export function OnboardingForm({ countries, currencies, timezones, defaultTimezone, platformDomain }: Props) {
  const [state, action] = useActionState(createOrganization, idleState);
  const t = useTranslations("onboarding");
  const te = useTranslations("errors");
  const err = useFieldError(state);

  const [name, setName] = useState("");
  const [slug, setSlug] = useState("");
  const [slugTouched, setSlugTouched] = useState(false);
  const [check, setCheck] = useState<SlugCheck | null>(null);

  // Suggest a slug from the business name until the host edits it.
  useEffect(() => {
    if (!slugTouched) setSlug(suggestSlug(name));
  }, [name, slugTouched]);

  // Check availability shortly after typing stops.
  useEffect(() => {
    if (slug.length < 3) {
      setCheck(null);
      return;
    }
    let cancelled = false;
    const timer = setTimeout(async () => {
      const result = await checkSlug(slug);
      if (!cancelled) setCheck(result);
    }, 400);
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [slug]);

  const liveSlugError =
    check && check.slug === slug.trim().toLowerCase() && check.problem ? te(`slug_${check.problem}`) : undefined;
  const slugAvailable = check && check.slug === slug.trim().toLowerCase() && check.problem === null;

  return (
    <form action={action} className="space-y-4" noValidate>
      <FormError state={state} />
      <Field name="name" label={t("businessName")} required maxLength={120} value={name} onChange={setName} error={err("name")} />

      <div className="space-y-1">
        <Field
          name="slug"
          label={t("slug")}
          required
          maxLength={30}
          value={slug}
          onChange={(v) => {
            setSlugTouched(true);
            setSlug(v);
          }}
          hint={`${slug || "your-name"}.${platformDomain} · ${t("slugHint")}`}
          error={err("slug") ?? liveSlugError}
        />
        {slugAvailable && !err("slug") && (
          <p className="text-sm text-teal-700" role="status">
            {t("slugAvailable")}
          </p>
        )}
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        <div className="space-y-1">
          <label htmlFor="country" className="block text-sm font-medium text-slate-800">
            {t("country")}
          </label>
          <select id="country" name="country" className={selectClass} defaultValue={countries[0]}>
            {countries.map((code) => (
              <option key={code} value={code}>
                {code === "KE" ? t("countries.KE") : code}
              </option>
            ))}
          </select>
        </div>
        <div className="space-y-1">
          <label htmlFor="currency" className="block text-sm font-medium text-slate-800">
            {t("currency")}
          </label>
          <select id="currency" name="currency" className={selectClass} defaultValue={currencies[0]}>
            {currencies.map((code) => (
              <option key={code} value={code}>
                {code}
              </option>
            ))}
          </select>
        </div>
      </div>

      <div className="space-y-1">
        <label htmlFor="timezone" className="block text-sm font-medium text-slate-800">
          {t("timezone")}
        </label>
        <select id="timezone" name="timezone" className={selectClass} defaultValue={defaultTimezone}>
          {timezones.map((tz) => (
            <option key={tz} value={tz}>
              {tz.replaceAll("_", " ")}
            </option>
          ))}
        </select>
        {err("timezone") && <p className="text-sm text-red-600">{err("timezone")}</p>}
      </div>

      <SubmitButton>{t("create")}</SubmitButton>
    </form>
  );
}
