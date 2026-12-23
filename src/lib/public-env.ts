/**
 * Public environment values. They are inlined into the browser bundle by
 * Next.js, so each one must be referenced literally (process.env.NEXT_PUBLIC_X).
 * Never put a secret here.
 */
export const publicEnv = {
  supabaseUrl: process.env.NEXT_PUBLIC_SUPABASE_URL ?? "",
  supabasePublishableKey: process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY ?? "",
  appUrl: (process.env.NEXT_PUBLIC_APP_URL ?? "").replace(/\/+$/, ""),
} as const;
