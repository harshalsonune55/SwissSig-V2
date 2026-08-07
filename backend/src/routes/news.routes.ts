import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import { getNewsHandler } from "../controllers/news.controller";

export const newsRouter = Router();

newsRouter.get("/", requireAuth, getNewsHandler);
