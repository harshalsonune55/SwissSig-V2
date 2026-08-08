import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import {
  listNotificationsHandler,
  markReadHandler,
  unreadCountHandler,
} from "../controllers/notifications.controller";

export const notificationsRouter = Router();

notificationsRouter.use(requireAuth);

// Literal paths before anything parameterised, as elsewhere.
notificationsRouter.get("/unread-count", unreadCountHandler);
notificationsRouter.post("/read", markReadHandler);
notificationsRouter.get("/", listNotificationsHandler);
