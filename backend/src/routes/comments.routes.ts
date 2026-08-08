import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  addCommentHandler,
  addCommentSchema,
  commentCountsHandler,
  commentCountsSchema,
  deleteCommentHandler,
  likeCommentHandler,
  likeCommentSchema,
  listCommentsHandler,
  unlikeCommentHandler,
} from "../controllers/comments.controller";

export const commentsRouter = Router();

commentsRouter.use(requireAuth);

// Counts first: otherwise "/counts" is swallowed by the "/:externalId" route below.
commentsRouter.post("/counts", validateBody(commentCountsSchema), commentCountsHandler);

commentsRouter.get("/:externalId", listCommentsHandler);
commentsRouter.post("/:externalId", validateBody(addCommentSchema), addCommentHandler);

// "/id/" prefixed so a comment id can never be read as a story id.
commentsRouter.delete("/id/:commentId", deleteCommentHandler);
commentsRouter.post("/id/:commentId/like", validateBody(likeCommentSchema), likeCommentHandler);
commentsRouter.delete("/id/:commentId/like", unlikeCommentHandler);
