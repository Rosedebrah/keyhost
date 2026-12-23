import { describe, expect, it } from "vitest";
import { z } from "zod";
import { authErrorCode, fieldErrors, formValues } from "./forms";

describe("formValues", () => {
  it("reads strings and defaults missing fields to empty", () => {
    const fd = new FormData();
    fd.set("email", "a@b.co");
    expect(formValues(fd, ["email", "password"])).toEqual({ email: "a@b.co", password: "" });
  });
});

describe("fieldErrors", () => {
  it("keeps the first error per field", () => {
    const schema = z.object({ email: z.email(), name: z.string().min(2) });
    const result = schema.safeParse({ email: "x", name: "" });
    expect(result.success).toBe(false);
    if (!result.success) {
      const errors = fieldErrors(result.error, (field) => (field === "email" ? "email" : "name"));
      expect(errors).toEqual({ email: "email", name: "name" });
    }
  });
});

describe("authErrorCode", () => {
  it("maps known Supabase Auth codes", () => {
    expect(authErrorCode("invalid_credentials")).toBe("invalid_credentials");
    expect(authErrorCode("over_email_send_rate_limit")).toBe("rate_limited");
  });

  it("hides unknown codes", () => {
    expect(authErrorCode("something_internal")).toBe("unexpected");
    expect(authErrorCode(undefined)).toBe("unexpected");
  });
});
