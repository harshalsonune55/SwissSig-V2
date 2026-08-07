import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  addCommentHandler,
  addCommentSchema,
  commentCountsHandler,
  commentCountsSchema,
  deleteCommentHandler,
  listCommentsHandler,
} from "../controllers/comments.controller";

export const commentsRouter = Router();

commentsRouter.use(requireAuth);

// Counts first: otherwise "/counts" is swallowed by the "/:externalId" route below.
commentsRouter.post("/counts", validateBody(commentCountsSchema), commentCountsHandler);

commentsRouter.get("/:externalId", listCommentsHandler);
commentsRouter.post("/:externalId", validateBody(addCommentSchema), addCommentHandler);
commentsRouter.delete("/id/:commentId", deleteCommentHandler);
