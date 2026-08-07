import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  deleteSavedHandler,
  makeListHandler,
  makeSaveHandler,
  saveArticleSchema,
} from "../controllers/saved.controller";

export const savedRouter = Router();

savedRouter.use(requireAuth);

savedRouter.post("/liked", validateBody(saveArticleSchema), makeSaveHandler("LIKE"));
savedRouter.post("/disliked", validateBody(saveArticleSchema), makeSaveHandler("DISLIKE"));

savedRouter.get("/liked", makeListHandler("LIKE"));
savedRouter.get("/disliked", makeListHandler("DISLIKE"));

savedRouter.delete("/:direction/:externalId", deleteSavedHandler);
