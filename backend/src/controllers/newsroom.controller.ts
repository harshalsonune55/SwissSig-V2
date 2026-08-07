import { NextFunction, Request, Response } from "express";
import { fetchNewsrooms } from "../services/news/youtubeProvider";

/**
 * The broadcasters the app reads from, with their logos.
 *
 * Deliberately unauthenticated: this is read by the onboarding hero, which runs before
 * anyone has an account. It exposes nothing but the publicly advertised identity of
 * publicly listed channels.
 */
export async function getNewsroomsHandler(_req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const newsrooms = await fetchNewsrooms();

    // Cacheable for a day at the edge as well as in the app — this list is effectively
    // static, and every first launch asks for it.
    res.set("Cache-Control", "public, max-age=86400");
    res.status(200).json({ newsrooms });
  } catch (err) {
    next(err);
  }
}
