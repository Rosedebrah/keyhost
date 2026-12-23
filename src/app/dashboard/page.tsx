import Link from "next/link";
import { redirect } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { listMemberships } from "@/lib/auth";

export async function generateMetadata() {
  const t = await getTranslations("dashboard");
  return { title: t("title") };
}

// Phase 1 placeholder: lists the caller's businesses. The real dashboard
// shell arrives in Phase 4.
export default async function DashboardPage() {
  const memberships = await listMemberships();
  if (memberships.length === 0) redirect("/onboarding");

  const t = await getTranslations("dashboard");
  const c = await getTranslations("common");

  return (
    <main className="mx-auto max-w-3xl px-4 py-10">
      <div className="flex items-center justify-between gap-4">
        <h1 className="text-2xl font-semibold">{t("title")}</h1>
        <form action="/auth/sign-out" method="post">
          <button className="rounded-lg px-3 py-2 text-sm font-medium text-slate-700 ring-1 ring-slate-300 hover:bg-white">
            {c("signOut")}
          </button>
        </form>
      </div>

      <ul className="mt-6 space-y-4">
        {memberships.map((m) => (
          <li key={m.organizationId} className="rounded-2xl bg-white p-5 shadow-sm ring-1 ring-slate-200">
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <h2 className="text-lg font-semibold">{m.organization.name}</h2>
              <span className="text-sm text-slate-500">{m.organization.slug}</span>
            </div>
            <dl className="mt-3 grid grid-cols-2 gap-2 text-sm">
              <dt className="text-slate-500">{t("role")}</dt>
              <dd>{t(`roles.${m.role}`)}</dd>
              <dt className="text-slate-500">{t("status")}</dt>
              <dd>{t(`statuses.${m.organization.status}`)}</dd>
            </dl>
            {m.organization.status === "pending_setup" && m.role === "owner" && (
              <p className="mt-3 rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-800">{t("pendingNote")}</p>
            )}
          </li>
        ))}
      </ul>

      <Link href="/onboarding" className="mt-6 inline-block text-sm font-medium text-teal-700 underline">
        {t("createAnother")}
      </Link>
    </main>
  );
}
