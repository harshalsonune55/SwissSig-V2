import { ApiError } from "../types";

/**
 * Reads a 1-based page or pageSize from a query string.
 *
 * Rejects rather than coerces: `?page=abc` silently becoming page 1 hides a client bug
 * until someone wonders why their paging never advances.
 *
 * This was copy-pasted verbatim in three controllers before the teammates feature needed a
 * fourth, fifth and sixth. The existing three are deliberately left alone for now — moving
 * them is a separate, behaviour-preserving change and does not belong in a feature commit.
 */
export function parsePositiveInt(raw: unknown, fallback: number, max: number): number {
  if (raw === undefined) return fallback;

  if (typeof raw !== "string" || !/^\d+$/.test(raw.trim())) {
    throw new ApiError(400, "VALIDATION_ERROR", "page and pageSize must be positive whole numbers");
  }

  const value = Number(raw.trim());
  if (value < 1) {
    throw new ApiError(400, "VALIDATION_ERROR", "page and pageSize must be positive whole numbers");
  }

  return Math.min(value, max);
}
