import { Router } from "express";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  listTeammatesHandler,
  markReadyHandler,
  markReadySchema,
  readyCountsHandler,
  readyCountsSchema,
  unmarkReadyHandler,
} from "../controllers/teammates.controller";

export const teammatesRouter = Router();

teammatesRouter.use(requireAuth);

// Counts first: otherwise "/counts" is swallowed by the "/:externalId" routes below.
teammatesRouter.post("/counts", validateBody(readyCountsSchema), readyCountsHandler);

teammatesRouter.get("/:externalId", listTeammatesHandler);
teammatesRouter.post("/:externalId", validateBody(markReadySchema), markReadyHandler);
teammatesRouter.delete("/:externalId", unmarkReadyHandler);
