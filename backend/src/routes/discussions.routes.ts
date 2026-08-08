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

// Literal paths first, or they are swallowed by "/:externalId".
discussionsRouter.post("/counts", validateBody(postCountsSchema), postCountsHandler);
// "/id/" prefixed so a post id can never be read as a hackathon id.
discussionsRouter.delete("/id/:postId", deletePostHandler);

discussionsRouter.get("/:externalId", listPostsHandler);
discussionsRouter.post("/:externalId", postLimiter, validateBody(addPostSchema), addPostHandler);
