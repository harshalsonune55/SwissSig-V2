import { Router } from "express";
import rateLimit from "express-rate-limit";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  listTeammatesHandler,
  markReadyHandler,
  markReadySchema,
  readyCountsHandler,
  readyCountsSchema,
  unmarkReadyHandler,
} from "../controllers/teammates.controller";

export const teammatesRouter = Router();

teammatesRouter.use(requireAuth);

// Counts first: otherwise "/counts" is swallowed by the "/:externalId" routes below.
teammatesRouter.post("/counts", validateBody(readyCountsSchema), readyCountsHandler);

/**
 * The roster is polled while the sheet is open, so it needs a ceiling of its own — and one
 * keyed per user, not per IP, so two people on the same wifi cannot starve each other.
 * 150 per 5 minutes is a read every two seconds sustained, comfortably above the client's
 * five-second interval and low enough to stop a runaway client.
 */
const rosterLimiter = rateLimit({
  windowMs: 5 * 60 * 1000,
  max: 150,
  standardHeaders: true,
  legacyHeaders: false,
  keyGenerator: (req) => req.userId ?? req.ip ?? "unknown",
  message: { error: "TOO_MANY_ATTEMPTS", message: "Slow down a moment." },
});

teammatesRouter.get("/:externalId", rosterLimiter, listTeammatesHandler);
teammatesRouter.post("/:externalId", validateBody(markReadySchema), markReadyHandler);
teammatesRouter.delete("/:externalId", unmarkReadyHandler);
