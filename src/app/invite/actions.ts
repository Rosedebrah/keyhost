"use server";

import { redirect } from "next/navigation";
import { toErrorCode } from "@/lib/db-errors";
import type { FormState } from "@/lib/forms";
import { createClient } from "@/lib/supabase/server";

export async function acceptInvitation(_prev: FormState, formData: FormData): Promise<FormState> {
  const token = formData.get("token");
  if (typeof token !== "string" || token.length < 20 || token.length > 200) {
    return { status: "error", error: "invitation_invalid" };
  }

  const supabase = await createClient();
  // The database checks that the signed-in, verified email matches the invitation.
  const { error } = await supabase.rpc("accept_invitation", { p_token: token });
  if (error) return { status: "error", error: toErrorCode(error) };

  redirect("/dashboard");
}
