import { NextFunction, Request, Response } from "express";
import * as notificationsService from "../services/notifications.service";
import { parsePositiveInt } from "../utils/pagination";

export async function listNotificationsHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const page = parsePositiveInt(req.query.page, 1, 1_000);
    const pageSize = parsePositiveInt(req.query.pageSize, 30, 100);
    const { notifications, total, unread } = await notificationsService.listNotifications(
      req.userId as string,
      page,
      pageSize
    );
    res.status(200).json({ notifications, unread, page, pageSize, total, hasMore: page * pageSize < total });
  } catch (err) {
    next(err);
  }
}

export async function markReadHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    await notificationsService.markAllRead(req.userId as string);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}

export async function unreadCountHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const unread = await notificationsService.unreadCount(req.userId as string);
    res.status(200).json({ unread });
  } catch (err) {
    next(err);
  }
}
