import Link from "next/link";
import { getTranslations } from "next-intl/server";

// Placeholder platform home page. The marketing page comes later; tenant
// websites are served on their own subdomains from Phase 3.
export default async function HomePage() {
  const t = await getTranslations("home");
  const c = await getTranslations("common");
  return (
    <main className="mx-auto flex min-h-dvh max-w-2xl flex-col justify-center px-4 py-16">
      <p className="text-sm font-medium uppercase tracking-wide text-teal-700">{c("appName")}</p>
      <h1 className="mt-2 text-4xl font-bold text-slate-900">{t("title")}</h1>
      <p className="mt-4 text-lg text-slate-600">{t("subtitle")}</p>
      <div className="mt-8 flex flex-wrap gap-3">
        <Link href="/sign-up" className="rounded-lg bg-teal-700 px-5 py-3 font-medium text-white hover:bg-teal-800">
          {t("getStarted")}
        </Link>
        <Link href="/sign-in" className="rounded-lg px-5 py-3 font-medium text-teal-800 ring-1 ring-teal-700/30 hover:bg-teal-50">
          {t("haveAccount")}
        </Link>
      </div>
    </main>
  );
}
