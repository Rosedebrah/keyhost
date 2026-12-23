import "server-only";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";

export type MemberRole = "owner" | "manager" | "staff";
export type OrgStatus = "pending_setup" | "trial" | "active" | "past_due" | "suspended" | "cancelled";

export interface Membership {
  organizationId: string;
  role: MemberRole;
  organization: { id: string; name: string; slug: string; status: OrgStatus };
}

/** The signed-in user, or a redirect to sign-in. */
export async function requireUser(nextPath = "/dashboard") {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect(`/sign-in?next=${encodeURIComponent(nextPath)}`);
  return { supabase, user };
}

/** The caller's active memberships, read through row level security. */
export async function listMemberships(): Promise<Membership[]> {
  const { supabase, user } = await requireUser();
  const { data, error } = await supabase
    .from("memberships")
    .select("organization_id, role, organizations!inner(id, name, slug, status)")
    .eq("user_id", user.id)
    .eq("status", "active")
    .order("created_at");

  if (error) throw new Error(`Could not load memberships: ${error.message}`);

  return (data ?? []).map((row) => {
    const org = row.organizations as unknown as Membership["organization"];
    return { organizationId: row.organization_id as string, role: row.role as MemberRole, organization: org };
  });
}

/**
 * Verifies that the caller is an active member of the organization with one
 * of the allowed roles. Call this BEFORE any service-role (admin) query.
 */
export async function requireMembership(organizationId: string, allowed: readonly MemberRole[]) {
  const { supabase, user } = await requireUser();
  const { data, error } = await supabase
    .from("memberships")
    .select("role")
    .eq("organization_id", organizationId)
    .eq("user_id", user.id)
    .eq("status", "active")
    .maybeSingle();

  if (error || !data || !allowed.includes(data.role as MemberRole)) {
    throw new Error("not_allowed");
  }
  return { supabase, user, role: data.role as MemberRole };
}
