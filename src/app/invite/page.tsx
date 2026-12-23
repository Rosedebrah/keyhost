import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { AuthCard } from "@/components/form";
import { createClient } from "@/lib/supabase/server";
import { AcceptForm } from "./accept-form";

export async function generateMetadata() {
  const t = await getTranslations("invite");
  return { title: t("title") };
}

export default async function InvitePage({ searchParams }: { searchParams: Promise<{ token?: string }> }) {
  const t = await getTranslations("invite");
  const c = await getTranslations("common");
  const { token } = await searchParams;

  if (!token) {
    return (
      <AuthCard title={t("title")}>
        <p className="text-slate-700">{t("missingToken")}</p>
      </AuthCard>
    );
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    const next = encodeURIComponent(`/invite?token=${encodeURIComponent(token)}`);
    return (
      <AuthCard title={t("title")} intro={t("signInFirst")}>
        <div className="flex flex-col gap-3">
          <Link href={`/sign-in?next=${next}`} className="rounded-lg bg-teal-700 px-4 py-2.5 text-center font-medium text-white">
            {c("signIn")}
          </Link>
          <Link href={`/sign-up?next=${next}`} className="text-center font-medium text-teal-700 underline">
            {c("signUp")}
          </Link>
        </div>
      </AuthCard>
    );
  }

  return (
    <AuthCard title={t("title")} intro={t("intro")}>
      <AcceptForm token={token} />
    </AuthCard>
  );
}
