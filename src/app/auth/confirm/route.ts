import type { EmailOtpType } from "@supabase/supabase-js";
import { NextResponse, type NextRequest } from "next/server";
import { serverEnv } from "@/lib/env";
import { safeNextPath } from "@/lib/safe-redirect";
import { createClient } from "@/lib/supabase/server";

const ALLOWED_TYPES: readonly EmailOtpType[] = ["email", "signup", "recovery", "email_change", "invite"];

/**
 * Landing point for links in Supabase emails (confirm email, reset password,
 * change email). Verifies the one-time token, which signs the user in, then
 * redirects to a local page. Redirects are built from NEXT_PUBLIC_APP_URL,
 * never from the request's Host header.
 */
export async function GET(request: NextRequest) {
  const appUrl = serverEnv().NEXT_PUBLIC_APP_URL;
  const params = request.nextUrl.searchParams;
  const tokenHash = params.get("token_hash");
  const type = params.get("type") as EmailOtpType | null;
  const code = params.get("code");
  const next = safeNextPath(params.get("next"), "/dashboard");

  const supabase = await createClient();

  if (tokenHash && type && ALLOWED_TYPES.includes(type)) {
    const { error } = await supabase.auth.verifyOtp({ type, token_hash: tokenHash });
    if (!error) return NextResponse.redirect(new URL(next, appUrl));
  } else if (code) {
    // PKCE links (used when the default Supabase email templates are kept).
    const { error } = await supabase.auth.exchangeCodeForSession(code);
    if (!error) return NextResponse.redirect(new URL(next, appUrl));
  }

  return NextResponse.redirect(new URL("/sign-in?error=link_invalid", appUrl));
}
