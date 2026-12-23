import { getTranslations } from "next-intl/server";
import { AuthCard } from "@/components/form";
import { safeNextPath } from "@/lib/safe-redirect";
import { SignUpForm } from "./sign-up-form";

export async function generateMetadata() {
  const t = await getTranslations("auth");
  return { title: t("signUpTitle") };
}

export default async function SignUpPage({ searchParams }: { searchParams: Promise<{ next?: string }> }) {
  const t = await getTranslations("auth");
  const { next } = await searchParams;
  return (
    <AuthCard title={t("signUpTitle")} intro={t("signUpIntro")}>
      <SignUpForm next={safeNextPath(next, "/onboarding")} />
    </AuthCard>
  );
}
