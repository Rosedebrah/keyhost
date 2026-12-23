import { getTranslations } from "next-intl/server";
import { AuthCard } from "@/components/form";
import { safeNextPath } from "@/lib/safe-redirect";
import { SignInForm } from "./sign-in-form";

export async function generateMetadata() {
  const t = await getTranslations("auth");
  return { title: t("signInTitle") };
}

export default async function SignInPage({
  searchParams,
}: {
  searchParams: Promise<{ next?: string; error?: string }>;
}) {
  const t = await getTranslations("auth");
  const { next, error } = await searchParams;
  return (
    <AuthCard title={t("signInTitle")}>
      <SignInForm next={safeNextPath(next)} linkInvalid={error === "link_invalid"} />
    </AuthCard>
  );
}
