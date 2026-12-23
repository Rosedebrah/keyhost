import { getTranslations } from "next-intl/server";
import { AuthCard } from "@/components/form";
import { requireUser } from "@/lib/auth";
import { ResetForm } from "./reset-form";

export async function generateMetadata() {
  const t = await getTranslations("auth");
  return { title: t("resetTitle") };
}

export default async function ResetPasswordPage() {
  await requireUser("/reset-password");
  const t = await getTranslations("auth");
  return (
    <AuthCard title={t("resetTitle")}>
      <ResetForm />
    </AuthCard>
  );
}
