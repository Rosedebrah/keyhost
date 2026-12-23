import { describe, expect, it } from "vitest";
import { toErrorCode } from "./db-errors";

describe("toErrorCode", () => {
  it("maps codes raised by database functions", () => {
    expect(toErrorCode({ code: "P0001", message: "slug_taken" })).toBe("slug_taken");
    expect(toErrorCode({ code: "P0001", message: "last_owner" })).toBe("last_owner");
  });

  it("maps the booking exclusion constraint", () => {
    expect(toErrorCode({ code: "23P01", message: "conflicting key value violates exclusion constraint" })).toBe(
      "booking_overlap",
    );
  });

  it("maps a slug unique violation", () => {
    expect(
      toErrorCode({ code: "23505", message: 'duplicate key value violates unique constraint "organizations_slug_key"' }),
    ).toBe("slug_taken");
  });

  it("maps row level security refusals", () => {
    expect(toErrorCode({ code: "42501", message: "new row violates row-level security policy" })).toBe("not_allowed");
  });

  it("never leaks unknown database messages", () => {
    expect(toErrorCode({ code: "XX000", message: "internal detail about table foo" })).toBe("unexpected");
    expect(toErrorCode(null)).toBe("unexpected");
  });
});
