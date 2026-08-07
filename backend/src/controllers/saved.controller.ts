import { Direction } from "@prisma/client";
import { NextFunction, Request, Response } from "express";
import { z } from "zod";
import * as savedService from "../services/savedArticles.service";
import { ApiError } from "../types";

export const saveArticleSchema = z.object({
  article: z.object({
    id: z.string(),
    title: z.string(),
    description: z.string().nullable().optional(),
    url: z.string().url(),
    urlToImage: z.string().nullable().optional(),
    sourceName: z.string().nullable().optional(),
    author: z.string().nullable().optional(),
    publishedAt: z.string(),
  }),
});

const DIRECTION_PARAM_MAP: Record<string, Direction> = {
  liked: "LIKE",
  disliked: "DISLIKE",
};

export function directionFromParam(param: string): Direction {
  const direction = DIRECTION_PARAM_MAP[param];
  if (!direction) {
    throw new ApiError(400, "INVALID_DIRECTION", `Unknown direction '${param}'`);
  }
  return direction;
}

export function makeSaveHandler(direction: Direction) {
  return async (req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const { article } = req.body as z.infer<typeof saveArticleSchema>;
      const result = await savedService.saveArticle(req.userId as string, direction, {
        ...article,
        description: article.description ?? null,
        urlToImage: article.urlToImage ?? null,
        sourceName: article.sourceName ?? null,
        author: article.author ?? null,
      });
      res.status(201).json(result);
    } catch (err) {
      next(err);
    }
  };
}

export function makeListHandler(direction: Direction) {
  return async (req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const page = Math.max(1, Number(req.query.page ?? 1));
      const pageSize = Math.min(50, Math.max(1, Number(req.query.pageSize ?? 20)));
      const { articles, total } = await savedService.listSaved(req.userId as string, direction, page, pageSize);
      res.status(200).json({ articles, page, pageSize, total });
    } catch (err) {
      next(err);
    }
  };
}

export async function deleteSavedHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const direction = directionFromParam(req.params.direction);
    await savedService.deleteSaved(req.userId as string, direction, req.params.externalId);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}
