import { Router } from "express";
import rateLimit from "express-rate-limit";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  addPostHandler,
  addPostSchema,
  deletePostHandler,
  listPostsHandler,
  postCountsHandler,
  postCountsSchema,
} from "../controllers/discussions.controller";

export const discussionsRouter = Router();

discussionsRouter.use(requireAuth);

/**
 * Generous for a conversation, tight enough to stop a room being flooded faster than anyone
 * can read it. Keyed on the user rather than the IP, and mounted after `requireAuth` so
 * `req.userId` exists by the time the key is computed.
 */
const postLimiter = rateLimit({
  windowMs: 5 * 60 * 1000,
  max: 20,
  standardHeaders: true,
  legacyHeaders: false,
  keyGenerator: (req) => req.userId ?? req.ip ?? "unknown",
  message: { error: "TOO_MANY_ATTEMPTS", message: "You're posting quickly. Give it a moment." },
});

/**
 * The room is polled while it is open, so reading it needs a ceiling of its own.
 *
 * Keyed on the user, which matters more than it looks: the global limiter in app.ts is
 * per-IP at 300 per 15 minutes, and two people testing on the same wifi share that budget.
 * A per-user allowance means one person's open room cannot starve another's.
 *
 * 150 per 5 minutes is one read every two seconds sustained — comfortably above the
 * client's polling interval, and low enough that a runaway client is stopped rather than
 * left to exhaust the box.
 */
const readLimiter = rateLimit({
  windowMs: 5 * 60 * 1000,
  max: 150,
  standardHeaders: true,
  legacyHeaders: false,
  keyGenerator: (req) => req.userId ?? req.ip ?? "unknown",
  message: { error: "TOO_MANY_ATTEMPTS", message: "Slow down a moment." },
});

// Literal paths first, or they are swallowed by "/:externalId".
discussionsRouter.post("/counts", validateBody(postCountsSchema), postCountsHandler);
// "/id/" prefixed so a post id can never be read as a hackathon id.
discussionsRouter.delete("/id/:postId", deletePostHandler);

discussionsRouter.get("/:externalId", readLimiter, listPostsHandler);
discussionsRouter.post("/:externalId", postLimiter, validateBody(addPostSchema), addPostHandler);
