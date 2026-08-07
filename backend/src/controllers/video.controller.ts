import { NextFunction, Request, Response } from "express";
import { fetchVideoPool } from "../services/news/youtubeProvider";
import { ApiError } from "../types";

/**
 * Query parameters arrive as strings from an untrusted client. `Number("abc")` is NaN and
 * `Number("")` is 0, either of which would page the rail into nonsense.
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

/** ISO 639-1, lowercased. */
function parseLanguage(raw: unknown): string {
  if (typeof raw !== "string") return "en";
  const code = raw.trim().toLowerCase();
  return /^[a-z]{2}$/.test(code) ? code : "en";
}

/** ISO-3166-1 alpha-2, lowercased. */
function parseCountry(raw: unknown): string | undefined {
  if (typeof raw !== "string") return undefined;
  const code = raw.trim().toLowerCase();
  return /^[a-z]{2}$/.test(code) ? code : undefined;
}

export async function getVideosHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const page = parsePositiveInt(req.query.page, 1, 10_000);
    const pageSize = parsePositiveInt(req.query.pageSize, 12, 30);
    const country = parseCountry(req.query.country);
    const language = parseLanguage(req.query.language);

    const { videos, degraded } = await fetchVideoPool(country, language);
    const offset = (page - 1) * pageSize;
    const slice = videos.slice(offset, offset + pageSize);

    // An empty rail is reported as an error rather than as "nothing to watch": the
    // broadcasters have not stopped posting, so the only way to get here is that none of
    // them could be reached, and the client must offer a retry.
    if (videos.length === 0) {
      throw new ApiError(
        503,
        "VIDEOS_UNAVAILABLE",
        "Video news is temporarily unavailable. Please try again."
      );
    }

    res.status(200).json({
      videos: slice,
      page,
      pageSize,
      totalResults: videos.length,
      hasMore: offset + pageSize < videos.length,
      degraded,
    });
  } catch (err) {
    next(err);
  }
}
