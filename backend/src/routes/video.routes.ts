import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import { getVideosHandler } from "../controllers/video.controller";

export const videoRouter = Router();

videoRouter.get("/", requireAuth, getVideosHandler);
