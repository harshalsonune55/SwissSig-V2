import { NextFunction, Request, Response } from "express";
import { z } from "zod";
import * as discussionsService from "../services/discussions.service";
import { parsePositiveInt } from "../utils/pagination";

export const addPostSchema = z.object({
  body: z.string().min(1).max(discussionsService.MAX_POST_LENGTH),
  replyToId: z.string().min(1).nullish(),
});

export const postCountsSchema = z.object({
  externalIds: z.array(z.string()).max(100),
});

export async function listPostsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const page = parsePositiveInt(req.query.page, 1, 10_000);
    const pageSize = parsePositiveInt(req.query.pageSize, 30, 100);
    const { posts, total } = await discussionsService.listPosts(
      req.params.externalId,
      req.userId as string,
      page,
      pageSize
    );
    res.status(200).json({ posts, page, pageSize, total, hasMore: page * pageSize < total });
  } catch (err) {
    next(err);
  }
}

export async function addPostHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const post = await discussionsService.addPost(
      req.userId as string,
      req.params.externalId,
      req.body.body,
      req.body.replyToId ?? null
    );
    res.status(201).json({ post });
  } catch (err) {
    next(err);
  }
}

export async function deletePostHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await discussionsService.deletePost(req.userId as string, req.params.postId);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}

export async function postCountsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const counts = await discussionsService.countPosts(req.body.externalIds);
    res.status(200).json({ counts });
  } catch (err) {
    next(err);
  }
}
