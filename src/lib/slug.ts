/**
 * Organization slug rules. The database is the source of truth (it also
 * checks the reserved list and uniqueness); this mirrors the format rule so
 * the form can give instant feedback.
 */
export const SLUG_MIN = 3;
export const SLUG_MAX = 30;

const SLUG_PATTERN = /^[a-z0-9][a-z0-9-]{1,28}[a-z0-9]$/;

export function normalizeSlug(input: string): string {
  return input.trim().toLowerCase();
}

export function isValidSlugFormat(slug: string): boolean {
  return SLUG_PATTERN.test(slug) && !slug.includes("--");
}

/**
 * Suggests a slug from a business name: "Sunny Stays Ltd." -> "sunny-stays-ltd".
 * Returns "" if nothing usable is left.
 */
export function suggestSlug(name: string): string {
  const slug = name
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, SLUG_MAX)
    .replace(/-+$/g, "");
  return slug.length >= SLUG_MIN ? slug : "";
}
