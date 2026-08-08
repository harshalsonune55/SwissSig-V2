import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  getMyProfileHandler,
  getProfileHandler,
  saveMyProfileHandler,
  saveProfileSchema,
} from "../controllers/profiles.controller";

export const profilesRouter = Router();

profilesRouter.use(requireAuth);

// "/me" first: otherwise it is swallowed by the "/:userId" route below, and the caller's own
// profile becomes a lookup for a user whose id is the literal string "me".
profilesRouter.get("/me", getMyProfileHandler);
// POST rather than PUT because the iOS client's HTTPMethod enum has only get/post/delete.
profilesRouter.post("/me", validateBody(saveProfileSchema), saveMyProfileHandler);

profilesRouter.get("/:userId", getProfileHandler);
