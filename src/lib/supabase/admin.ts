import "server-only";
import { createClient } from "@supabase/supabase-js";
import { serverEnv } from "@/lib/env";

/**
 * Service-role client. It BYPASSES row level security.
 *
 * Rules:
 *  - server code only (the "server-only" import breaks any client bundle that imports it);
 *  - call it only AFTER the code has checked the caller's membership and role
 *    with the normal client (see requireMembership in lib/auth.ts);
 *  - always filter by the organization id that was verified, never one from the request.
 */
export function createAdminClient() {
  const env = serverEnv();
  return createClient(env.NEXT_PUBLIC_SUPABASE_URL, env.SUPABASE_SECRET_KEY, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
}
