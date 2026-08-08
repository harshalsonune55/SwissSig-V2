import { Router } from "express";
import rateLimit from "express-rate-limit";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";
import {
  acceptRequestHandler,
  declineRequestHandler,
  listConnectionsHandler,
  makeListRequestsHandler,
  pendingCountHandler,
  removeConnectionHandler,
  sendRequestHandler,
  sendRequestSchema,
  withdrawRequestHandler,
} from "../controllers/connections.controller";

export const connectionsRouter = Router();

connectionsRouter.use(requireAuth);

/**
 * A connection request is a notification pushed at a stranger, so its ceiling is also the
 * anti-harassment control — someone cannot work through a whole roster in a minute.
 *
 * Keyed on the user rather than the IP, and mounted after `requireAuth` so `req.userId`
 * exists by the time the key is computed. That is the opposite order to auth.routes, where
 * the limiter necessarily runs before anyone is authenticated.
 */
const requestLimiter = rateLimit({
  windowMs: 60 * 60 * 1000,
  max: 30,
  standardHeaders: true,
  legacyHeaders: false,
  keyGenerator: (req) => req.userId ?? req.ip ?? "unknown",
  message: { error: "TOO_MANY_ATTEMPTS", message: "You've sent a lot of requests. Try again later." },
});

// Literal paths before the parameterised ones, or "/requests" is read as a connection id.
connectionsRouter.get("/requests/incoming", makeListRequestsHandler("incoming"));
connectionsRouter.get("/requests/outgoing", makeListRequestsHandler("outgoing"));
connectionsRouter.get("/requests/pending-count", pendingCountHandler);
connectionsRouter.post("/requests", requestLimiter, validateBody(sendRequestSchema), sendRequestHandler);
connectionsRouter.post("/requests/:requestId/accept", acceptRequestHandler);
connectionsRouter.post("/requests/:requestId/decline", declineRequestHandler);
connectionsRouter.delete("/requests/:requestId", withdrawRequestHandler);

connectionsRouter.get("/", listConnectionsHandler);
connectionsRouter.delete("/:connectionId", removeConnectionHandler);
