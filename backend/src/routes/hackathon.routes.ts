import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import { getHackathonsHandler } from "../controllers/hackathon.controller";

export const hackathonRouter = Router();

hackathonRouter.get("/", requireAuth, getHackathonsHandler);
