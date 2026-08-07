import { NextFunction, Request, Response } from "express";
import { fetchHackathons } from "../services/hackathons/hackathonAggregator";
import { ApiError } from "../types";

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

export async function getHackathonsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const page = parsePositiveInt(req.query.page, 1, 1_000);
    const pageSize = parsePositiveInt(req.query.pageSize, 20, 50);

    const { hackathons, degraded } = await fetchHackathons();

    if (hackathons.length === 0) {
      // Devpost has not stopped listing events, so the only way here is that it could not
      // be reached. The client must offer a retry rather than "nothing on".
      throw new ApiError(503, "HACKATHONS_UNAVAILABLE", "Hackathon listings are temporarily unavailable.");
    }

    const offset = (page - 1) * pageSize;

    res.status(200).json({
      hackathons: hackathons.slice(offset, offset + pageSize),
      page,
      pageSize,
      totalResults: hackathons.length,
      hasMore: offset + pageSize < hackathons.length,
      degraded,
    });
  } catch (err) {
    next(err);
  }
}
