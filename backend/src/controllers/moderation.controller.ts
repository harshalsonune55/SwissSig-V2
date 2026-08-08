import { NextFunction, Request, Response } from "express";
import { z } from "zod";
import * as moderationService from "../services/moderation.service";

export const blockSchema = z.object({
  userId: z.string().min(1),
});

export const reportSchema = z.object({
  targetType: z.enum(["PROFILE", "POST"]),
  targetId: z.string().min(1),
  reason: z.enum(["SPAM", "HARASSMENT", "INAPPROPRIATE", "IMPERSONATION", "OTHER"]),
  detail: z.string().trim().max(500).nullish(),
});

export async function blockHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await moderationService.block(req.userId as string, req.body.userId);
    res.status(201).json({ blocked: true });
  } catch (err) {
    next(err);
  }
}

export async function unblockHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await moderationService.unblock(req.userId as string, req.params.userId);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}

export async function listBlockedHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const blocked = await moderationService.listBlocked(req.userId as string);
    res.status(200).json({ blocked });
  } catch (err) {
    next(err);
  }
}

export async function reportHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const result = await moderationService.report(
      req.userId as string,
      req.body.targetType,
      req.body.targetId,
      req.body.reason,
      req.body.detail ?? null
    );
    res.status(201).json(result);
  } catch (err) {
    next(err);
  }
}
