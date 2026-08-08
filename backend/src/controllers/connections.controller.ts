import { NextFunction, Request, Response } from "express";
import { z } from "zod";
import * as connectionsService from "../services/connections.service";
import { parsePositiveInt } from "../utils/pagination";

export const sendRequestSchema = z.object({
  recipientId: z.string().min(1),
  externalId: z.string().min(1),
  message: z.string().trim().max(connectionsService.MAX_MESSAGE_LENGTH).nullish(),
});

export async function sendRequestHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const result = await connectionsService.sendRequest(
      req.userId as string,
      req.body.recipientId,
      req.body.externalId,
      req.body.message ?? null
    );
    // "existing" is a repeat tap on a request already open — a 200, not a 201, and never an
    // error: the caller's intent is satisfied either way.
    res.status(result.status === "created" ? 201 : 200).json(result);
  } catch (err) {
    next(err);
  }
}

export function makeListRequestsHandler(direction: "incoming" | "outgoing") {
  return async (req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const page = parsePositiveInt(req.query.page, 1, 1_000);
      const pageSize = parsePositiveInt(req.query.pageSize, 20, 50);
      const { requests, total } = await connectionsService.listRequests(
        req.userId as string,
        direction,
        page,
        pageSize
      );
      res.status(200).json({ requests, page, pageSize, total, hasMore: page * pageSize < total });
    } catch (err) {
      next(err);
    }
  };
}

export async function acceptRequestHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await connectionsService.acceptRequest(req.userId as string, req.params.requestId);
    res.status(200).json({ accepted: true });
  } catch (err) {
    next(err);
  }
}

export async function declineRequestHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await connectionsService.declineRequest(req.userId as string, req.params.requestId);
    res.status(200).json({ declined: true });
  } catch (err) {
    next(err);
  }
}

export async function withdrawRequestHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await connectionsService.withdrawRequest(req.userId as string, req.params.requestId);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}

export async function listConnectionsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const page = parsePositiveInt(req.query.page, 1, 1_000);
    const pageSize = parsePositiveInt(req.query.pageSize, 20, 50);
    const { connections, total } = await connectionsService.listConnections(req.userId as string, page, pageSize);
    res.status(200).json({ connections, page, pageSize, total, hasMore: page * pageSize < total });
  } catch (err) {
    next(err);
  }
}

export async function removeConnectionHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await connectionsService.removeConnection(req.userId as string, req.params.connectionId);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}

/** Just the count, for the badge — cheap enough to call on foreground. */
export async function pendingCountHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const pending = await connectionsService.countIncoming(req.userId as string);
    res.status(200).json({ pending });
  } catch (err) {
    next(err);
  }
}
