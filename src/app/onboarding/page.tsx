import { getTranslations } from "next-intl/server";
import { AuthCard } from "@/components/form";
import { requireUser } from "@/lib/auth";
import { DEFAULT_TIMEZONE, SUPPORTED_COUNTRIES, SUPPORTED_CURRENCIES } from "@/lib/validation/organization";
import { OnboardingForm } from "./onboarding-form";

export async function generateMetadata() {
  const t = await getTranslations("onboarding");
  return { title: t("title") };
}

export default async function OnboardingPage() {
  await requireUser("/onboarding");
  const t = await getTranslations("onboarding");
  const timezones = Intl.supportedValuesOf("timeZone");

  return (
    <AuthCard title={t("title")} intro={t("intro")}>
      <OnboardingForm
        countries={SUPPORTED_COUNTRIES}
        currencies={SUPPORTED_CURRENCIES}
        timezones={timezones.includes(DEFAULT_TIMEZONE) ? timezones : [DEFAULT_TIMEZONE, ...timezones]}
        defaultTimezone={DEFAULT_TIMEZONE}
        // PLACEHOLDER until Phase 3 adds PLATFORM_DOMAIN.
        platformDomain="[PLATFORM_DOMAIN]"
      />
    </AuthCard>
  );
}
