/**
 * Tenant isolation through the real Supabase API (PostgREST + Storage + Auth),
 * the same path the browser and server use.
 *
 * Needs the local stack: `npx supabase start`, values in .env.local, then
 * `npm run test:integration`. Skipped automatically when the env is missing.
 */
import { randomUUID } from "node:crypto";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

try {
  process.loadEnvFile(".env.local");
} catch {
  // fine: variables may come from the shell instead
}

const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const publishableKey = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
const secretKey = process.env.SUPABASE_SECRET_KEY;
const configured = Boolean(url && publishableKey && secretKey);

if (configured && !/^https?:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(url ?? "")) {
  // These tests create and delete users: never point them at production.
  throw new Error("Integration tests only run against a local Supabase (127.0.0.1 or localhost).");
}

const PASSWORD = "Integration-Test-2027";
const run = randomUUID().slice(0, 8);

interface Tenant {
  userId: string;
  email: string;
  client: SupabaseClient;
  orgId: string;
}

describe.skipIf(!configured)("tenant isolation through the API", () => {
  let admin: SupabaseClient;
  let a: Tenant;
  let b: Tenant;
  let propertyA: string;
  let bookingA: string;
  const exportTokenA = `export-${randomUUID()}-${randomUUID()}`;
  const privatePathA = () => `${a.orgId}/inspections/${run}/photo.png`;
  const publicPathA = () => `${a.orgId}/gallery/${run}/front.png`;
  // 1x1 transparent PNG
  const png = Buffer.from(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=",
    "base64",
  );

  async function makeTenant(label: string): Promise<Tenant> {
    const email = `${label}-${run}@test.local`;
    const created = await admin.auth.admin.createUser({ email, password: PASSWORD, email_confirm: true });
    if (created.error || !created.data.user) throw created.error ?? new Error("no user");

    const client = createClient(url!, publishableKey!, { auth: { persistSession: false } });
    const signedIn = await client.auth.signInWithPassword({ email, password: PASSWORD });
    if (signedIn.error) throw signedIn.error;

    const org = await client.rpc("create_organization", {
      p_name: `Tenant ${label}`,
      p_slug: `${label}-${run}`,
      p_country: "KE",
      p_currency: "KES",
      p_timezone: "Africa/Nairobi",
    });
    if (org.error) throw org.error;

    // Simulate the installation fee being paid (Phase 3 does this via webhook).
    const activated = await admin.from("organizations").update({ status: "active" }).eq("id", org.data);
    if (activated.error) throw activated.error;

    return { userId: created.data.user.id, email, client, orgId: org.data as string };
  }

  beforeAll(async () => {
    admin = createClient(url!, secretKey!, { auth: { persistSession: false, autoRefreshToken: false } });
    a = await makeTenant("tenant-a");
    b = await makeTenant("tenant-b");

    // Tenant A data, created by A itself through RLS
    const property = await a.client
      .from("properties")
      .insert({ organization_id: a.orgId, name: "A property" })
      .select("id")
      .single();
    if (property.error) throw property.error;
    propertyA = property.data.id;

    const unit = await a.client
      .from("units")
      .insert({ organization_id: a.orgId, property_id: propertyA, name: "A unit", slug: "a-unit" })
      .select("id")
      .single();
    if (unit.error) throw unit.error;

    const booking = await a.client
      .from("bookings")
      .insert({
        organization_id: a.orgId,
        unit_id: unit.data.id,
        check_in: "2027-04-01",
        check_out: "2027-04-04",
        status: "confirmed",
        source: "manual",
      })
      .select("id")
      .single();
    if (booking.error) throw booking.error;
    bookingA = booking.data.id;

    // Server-side rows (as the service role would write them)
    const payment = await admin.from("payments").insert({
      organization_id: a.orgId,
      booking_id: bookingA,
      kind: "deposit",
      method: "paystack",
      status: "succeeded",
      amount: 500000,
      currency: "KES",
      paystack_reference: `ref-${run}`,
    });
    if (payment.error) throw payment.error;

    const feed = await admin.from("calendar_feeds").insert({
      organization_id: a.orgId,
      unit_id: unit.data.id,
      direction: "export",
      platform: "direct",
      name: "Export",
      export_token: exportTokenA,
    });
    if (feed.error) throw feed.error;

    // Files uploaded by A
    const up1 = await a.client.storage.from("private-media").upload(privatePathA(), png, { contentType: "image/png" });
    if (up1.error) throw up1.error;
    const up2 = await a.client.storage.from("public-media").upload(publicPathA(), png, { contentType: "image/png" });
    if (up2.error) throw up2.error;
  });

  afterAll(async () => {
    if (!admin) return;
    if (a) {
      await admin.storage.from("private-media").remove([privatePathA()]);
      await admin.storage.from("public-media").remove([publicPathA()]);
    }
    for (const t of [a, b]) {
      if (!t) continue;
      await admin.from("organizations").delete().eq("id", t.orgId);
      await admin.auth.admin.deleteUser(t.userId);
    }
  });

  it("A can read its own data (sanity check)", async () => {
    const { data } = await a.client.from("properties").select("id").eq("id", propertyA);
    expect(data).toHaveLength(1);
  });

  it("B cannot read A's property, booking or organization, even by id", async () => {
    expect((await b.client.from("properties").select("id").eq("id", propertyA)).data).toEqual([]);
    expect((await b.client.from("bookings").select("id").eq("id", bookingA)).data).toEqual([]);
    expect((await b.client.from("organizations").select("id").eq("id", a.orgId)).data).toEqual([]);
  });

  it("B cannot read A's payments or find them by reference", async () => {
    expect((await b.client.from("payments").select("id").eq("paystack_reference", `ref-${run}`)).data).toEqual([]);
    expect((await b.client.from("payments").select("id").eq("organization_id", a.orgId)).data).toEqual([]);
  });

  it("B cannot read A's calendar link by guessing the token", async () => {
    expect((await b.client.from("calendar_feeds").select("id").eq("export_token", exportTokenA)).data).toEqual([]);
  });

  it("B cannot list A's team or their email addresses", async () => {
    const { data } = await b.client.rpc("list_org_members", { p_org: a.orgId });
    expect(data).toEqual([]);
  });

  it("B cannot write into A's organization", async () => {
    const insert = await b.client.from("properties").insert({ organization_id: a.orgId, name: "Hijack" });
    expect(insert.error?.code).toBe("42501");

    const update = await b.client.from("properties").update({ name: "pwned" }).eq("id", propertyA).select("id");
    expect(update.data).toEqual([]);
    const check = await a.client.from("properties").select("name").eq("id", propertyA).single();
    expect(check.data?.name).toBe("A property");
  });

  it("B cannot invite itself into A", async () => {
    const { error } = await b.client.rpc("create_invitation", { p_org: a.orgId, p_email: b.email, p_role: "owner" });
    expect(error?.message).toBe("not_allowed");
  });

  it("B cannot download, sign or list A's private photos", async () => {
    const download = await b.client.storage.from("private-media").download(privatePathA());
    expect(download.data).toBeNull();
    expect(download.error).not.toBeNull();

    const signed = await b.client.storage.from("private-media").createSignedUrl(privatePathA(), 60);
    expect(signed.data).toBeNull();

    const list = await b.client.storage.from("private-media").list(`${a.orgId}/inspections/${run}`);
    expect(list.data ?? []).toEqual([]);
  });

  it("B cannot upload into, overwrite or delete A's files", async () => {
    const upload = await b.client.storage
      .from("private-media")
      .upload(`${a.orgId}/inspections/${run}/evil.png`, png, { contentType: "image/png" });
    expect(upload.error).not.toBeNull();

    const overwrite = await b.client.storage
      .from("public-media")
      .upload(publicPathA(), png, { contentType: "image/png", upsert: true });
    expect(overwrite.error).not.toBeNull();

    await b.client.storage.from("private-media").remove([privatePathA()]);
    const stillThere = await a.client.storage.from("private-media").download(privatePathA());
    expect(stillThere.error).toBeNull();
  });

  it("A private photo is not reachable through a public URL", async () => {
    const { data } = a.client.storage.from("private-media").getPublicUrl(privatePathA());
    const response = await fetch(data.publicUrl);
    expect(response.ok).toBe(false);
  });

  it("A signed-out visitor sees nothing", async () => {
    const anon = createClient(url!, publishableKey!, { auth: { persistSession: false } });
    const { error } = await anon.from("properties").select("id");
    expect(error?.code).toBe("42501");
  });
});
