import { NextResponse } from "next/server";
import { serverEnv } from "@/lib/env";
import { createClient } from "@/lib/supabase/server";

// POST only: a link or image cannot sign someone out (CSRF-safe).
export async function POST() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  return NextResponse.redirect(new URL("/sign-in", serverEnv().NEXT_PUBLIC_APP_URL), { status: 303 });
}
