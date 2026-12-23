import { getTranslations } from "next-intl/server";
import { AuthCard } from "@/components/form";
import { ForgotForm } from "./forgot-form";

export async function generateMetadata() {
  const t = await getTranslations("auth");
  return { title: t("forgotTitle") };
}

export default async function ForgotPasswordPage() {
  const t = await getTranslations("auth");
  return (
    <AuthCard title={t("forgotTitle")} intro={t("forgotIntro")}>
      <ForgotForm />
    </AuthCard>
  );
}
