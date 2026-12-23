import { describe, expect, it } from "vitest";
import { isValidSlugFormat, normalizeSlug, suggestSlug } from "./slug";

describe("isValidSlugFormat", () => {
  it.each(["abc", "sunny-stays", "a1b", "123", "a".repeat(30)])("accepts %s", (slug) => {
    expect(isValidSlugFormat(slug)).toBe(true);
  });

  it.each([
    ["too short", "ab"],
    ["too long", "a".repeat(31)],
    ["uppercase", "Sunny"],
    ["leading hyphen", "-abc"],
    ["trailing hyphen", "abc-"],
    ["double hyphen", "ab--cd"],
    ["underscore", "my_place"],
    ["dot", "my.place"],
    ["space", "my place"],
    ["unicode", "café"],
    ["empty", ""],
  ])("rejects %s", (_label, slug) => {
    expect(isValidSlugFormat(slug)).toBe(false);
  });
});

describe("normalizeSlug", () => {
  it("trims and lowercases", () => {
    expect(normalizeSlug("  Sunny-Stays ")).toBe("sunny-stays");
  });
});

describe("suggestSlug", () => {
  it("turns a business name into a slug", () => {
    expect(suggestSlug("Sunny Stays Ltd.")).toBe("sunny-stays-ltd");
  });

  it("removes accents", () => {
    expect(suggestSlug("Café Élan")).toBe("cafe-elan");
  });

  it("never ends with a hyphen after cutting to 30 characters", () => {
    const slug = suggestSlug("The Very Long Business Name Of Holiday Homes");
    expect(slug.length).toBeLessThanOrEqual(30);
    expect(isValidSlugFormat(slug)).toBe(true);
  });

  it("returns empty when nothing usable is left", () => {
    expect(suggestSlug("!!")).toBe("");
  });
});
