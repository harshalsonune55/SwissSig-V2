import { Router } from "express";
import rateLimit from "express-rate-limit";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  blockHandler,
  blockSchema,
  listBlockedHandler,
  reportHandler,
  reportSchema,
  unblockHandler,
} from "../controllers/moderation.controller";

export const moderationRouter = Router();

moderationRouter.use(requireAuth);

/**
 * Reports carry weight — three distinct ones hide a message — so the rate at which one
 * account can file them is itself a control against using the report button as a weapon.
 * Keyed per user, mounted after requireAuth so req.userId exists.
 *
 * Blocking is not limited. Someone who needs to block a lot of people in a hurry is
 * exactly the person a rate limit must not stand in front of.
 */
const reportLimiter = rateLimit({
  windowMs: 60 * 60 * 1000,
  max: 20,
  standardHeaders: true,
  legacyHeaders: false,
  keyGenerator: (req) => req.userId ?? req.ip ?? "unknown",
  message: { error: "TOO_MANY_ATTEMPTS", message: "You've reported a lot recently. Try again later." },
});

moderationRouter.get("/blocks", listBlockedHandler);
moderationRouter.post("/blocks", validateBody(blockSchema), blockHandler);
moderationRouter.delete("/blocks/:userId", unblockHandler);

moderationRouter.post("/reports", reportLimiter, validateBody(reportSchema), reportHandler);
