import { NextFunction, Request, Response } from "express";
import { z } from "zod";
import * as teammatesService from "../services/teammates.service";
import { ConnectionState } from "../services/profiles.service";
import { parsePositiveInt } from "../utils/pagination";

export const markReadySchema = z.object({
  note: z.string().trim().max(teammatesService.MAX_NOTE_LENGTH).nullish(),
});

export const readyCountsSchema = z.object({
  externalIds: z.array(z.string()).max(100),
});

/**
 * Stage 3 replaces this with a real per-hackathon lookup in connections.service. Until
 * connections exist nobody is connected, and returning "none" for everyone keeps the wire
 * shape final from the first release so the client never has to change.
 */
async function resolveStatesStub(userIds: string[]): Promise<Map<string, ConnectionState>> {
  return new Map(userIds.map((id) => [id, "none" as ConnectionState]));
}

export async function markReadyHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await teammatesService.markReady(req.userId as string, req.params.externalId, req.body.note ?? null);
    res.status(200).json({ isReady: true });
  } catch (err) {
    next(err);
  }
}

export async function unmarkReadyHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await teammatesService.unmarkReady(req.userId as string, req.params.externalId);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}

export async function listTeammatesHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const viewerId = req.userId as string;
    const externalId = req.params.externalId;
    const page = parsePositiveInt(req.query.page, 1, 1_000);
    const pageSize = parsePositiveInt(req.query.pageSize, 20, 50);

    // Both in one response: the roster and whether the caller is on it. Two requests to
    // draw one screen is a round trip the sheet does not need.
    const [{ teammates, total }, isReady] = await Promise.all([
      teammatesService.listTeammates(externalId, viewerId, page, pageSize, resolveStatesStub),
      teammatesService.isReady(viewerId, externalId),
    ]);

    res.status(200).json({
      teammates,
      isReady,
      page,
      pageSize,
      total,
      hasMore: page * pageSize < total,
    });
  } catch (err) {
    next(err);
  }
}

export async function readyCountsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const counts = await teammatesService.countReady(req.body.externalIds);
    res.status(200).json({ counts });
  } catch (err) {
    next(err);
  }
}
