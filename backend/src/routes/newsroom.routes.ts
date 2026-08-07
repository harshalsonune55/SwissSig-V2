import { Router } from "express";
import { getNewsroomsHandler } from "../controllers/newsroom.controller";

export const newsroomRouter = Router();

// No `requireAuth`: onboarding shows this before the reader has an account.
newsroomRouter.get("/", getNewsroomsHandler);
