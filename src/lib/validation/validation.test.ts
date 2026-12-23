import { describe, expect, it } from "vitest";
import { signUpSchema, signInSchema, resetPasswordSchema } from "./auth";
import { createOrganizationSchema } from "./organization";

describe("signUpSchema", () => {
  const valid = { email: " Host@Example.com ", password: "Sunshine2027", confirmPassword: "Sunshine2027" };

  it("accepts a valid sign-up and normalises the email", () => {
    const result = signUpSchema.parse(valid);
    expect(result.email).toBe("host@example.com");
  });

  it.each([
    ["too short", "Sun1"],
    ["no uppercase", "sunshine2027"],
    ["no lowercase", "SUNSHINE2027"],
    ["no digit", "SunshineDays"],
  ])("rejects a weak password (%s)", (_label, password) => {
    expect(signUpSchema.safeParse({ ...valid, password, confirmPassword: password }).success).toBe(false);
  });

  it("rejects mismatched passwords", () => {
    expect(signUpSchema.safeParse({ ...valid, confirmPassword: "Sunshine2028" }).success).toBe(false);
  });

  it("rejects an invalid email", () => {
    expect(signUpSchema.safeParse({ ...valid, email: "not-an-email" }).success).toBe(false);
  });
});

describe("signInSchema", () => {
  it("requires a password", () => {
    expect(signInSchema.safeParse({ email: "a@b.co", password: "" }).success).toBe(false);
  });
});

describe("resetPasswordSchema", () => {
  it("applies the same password rules", () => {
    expect(resetPasswordSchema.safeParse({ password: "weak", confirmPassword: "weak" }).success).toBe(false);
    expect(resetPasswordSchema.safeParse({ password: "Sunshine2027", confirmPassword: "Sunshine2027" }).success).toBe(
      true,
    );
  });
});

describe("createOrganizationSchema", () => {
  const valid = {
    name: "Sunny Stays",
    slug: " Sunny-Stays ",
    country: "KE",
    currency: "KES",
    timezone: "Africa/Nairobi",
  };

  it("accepts valid details and normalises the slug", () => {
    expect(createOrganizationSchema.parse(valid).slug).toBe("sunny-stays");
  });

  it("rejects a bad slug", () => {
    expect(createOrganizationSchema.safeParse({ ...valid, slug: "a" }).success).toBe(false);
  });

  it("rejects an unknown timezone", () => {
    expect(createOrganizationSchema.safeParse({ ...valid, timezone: "Mars/Olympus" }).success).toBe(false);
  });

  it("rejects unsupported currencies", () => {
    expect(createOrganizationSchema.safeParse({ ...valid, currency: "USD" }).success).toBe(false);
  });
});
