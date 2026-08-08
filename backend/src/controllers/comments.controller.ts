import { NextFunction, Request, Response } from "express";
import { z } from "zod";
import * as commentsService from "../services/comments.service";
import { ApiError } from "../types";

export const addCommentSchema = z.object({
  body: z.string().min(1).max(commentsService.MAX_COMMENT_LENGTH),
  replyToId: z.string().min(1).nullish(),
  /// Sent by the client so a notification can name the story. The server has no articles
  /// table to look it up in — stories live in publishers' feeds, not here.
  subjectTitle: z.string().trim().max(200).nullish(),
});

export const likeCommentSchema = z.object({
  subjectTitle: z.string().trim().max(200).nullish(),
});

export const commentCountsSchema = z.object({
  externalIds: z.array(z.string()).max(100),
});

/**
 * Query parameters arrive as strings from an untrusted client, so each is validated
 * rather than coerced — `Number("abc")` is NaN and `Number("")` is 0, either of which
 * would page a thread into nonsense.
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

export async function listCommentsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const page = parsePositiveInt(req.query.page, 1, 10_000);
    const pageSize = parsePositiveInt(req.query.pageSize, 30, 100);

    const { comments, total } = await commentsService.listComments(
      req.params.externalId,
      req.userId as string,
      page,
      pageSize
    );

    res.status(200).json({ comments, page, pageSize, total, hasMore: page * pageSize < total });
  } catch (err) {
    next(err);
  }
}

export async function addCommentHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const { body, replyToId, subjectTitle } = req.body as z.infer<typeof addCommentSchema>;
    const comment = await commentsService.addComment(
      req.userId as string,
      req.params.externalId,
      body,
      replyToId ?? null,
      subjectTitle ?? null
    );
    res.status(201).json({ comment });
  } catch (err) {
    next(err);
  }
}

export async function deleteCommentHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await commentsService.deleteComment(req.userId as string, req.params.commentId);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}

/** One request for a whole page of cards, rather than one per card. */
export async function commentCountsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const { externalIds } = req.body as z.infer<typeof commentCountsSchema>;
    res.status(200).json({ counts: await commentsService.countComments(externalIds) });
  } catch (err) {
    next(err);
  }
}

export async function likeCommentHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const result = await commentsService.likeComment(
      req.userId as string,
      req.params.commentId,
      req.body?.subjectTitle ?? null
    );
    res.status(200).json(result);
  } catch (err) {
    next(err);
  }
}

export async function unlikeCommentHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const result = await commentsService.unlikeComment(req.userId as string, req.params.commentId);
    res.status(200).json(result);
  } catch (err) {
    next(err);
  }
}
