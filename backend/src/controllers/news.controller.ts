import { NextFunction, Request, Response } from "express";
import { fetchFeed, parseTopic } from "../services/news/feed.service";
import { ApiError } from "../types";

/**
 * Query parameters arrive as strings from an untrusted client. `Number("abc")` is NaN and
 * `Number("")` is 0, either of which would page the feed into nonsense, so each value is
 * validated rather than coerced.
 */
function parsePositiveInt(raw: unknown, fallback: number, max: number): number {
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

/** ISO-3166-1 alpha-2, lowercased. */
function parseCountry(raw: unknown): string | undefined {
  if (typeof raw !== "string") return undefined;
  const code = raw.trim().toLowerCase();
  return /^[a-z]{2}$/.test(code) ? code : undefined;
}

/** ISO 639-1, lowercased. */
function parseLanguage(raw: unknown): string {
  if (typeof raw !== "string") return "en";
  const code = raw.trim().toLowerCase();
  return /^[a-z]{2}$/.test(code) ? code : "en";
}

export async function getNewsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const page = parsePositiveInt(req.query.page, 1, 10_000);
    const pageSize = parsePositiveInt(req.query.pageSize, 20, 50);
    // `category` is the historical name for this parameter; `topic` is the current one.
    const topic = parseTopic(req.query.topic ?? req.query.category);
    const country = parseCountry(req.query.country);
    const language = parseLanguage(req.query.language);

    const { articles, totalResults, hasMore, degraded } = await fetchFeed({
      page,
      pageSize,
      topic,
      country,
      language,
    });

    res.status(200).json({ articles, page, pageSize, totalResults, hasMore, topic, degraded });
  } catch (err) {
    next(err);
  }
}
