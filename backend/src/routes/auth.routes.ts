import { Router } from "express";
import rateLimit from "express-rate-limit";
import {
  appleSignInHandler,
  credentialsSchema,
  deleteAccountHandler,
  googleSignInHandler,
  loginHandler,
  meHandler,
  signupHandler,
  socialSignInSchema,
} from "../controllers/auth.controller";
import { requireAuth } from "../middleware/auth";
import { validateBody } from "../middleware/validate";

export const authRouter = Router();

/**
 * A dedicated, much tighter limit than the global one. The global 300-per-15-minutes
 * budget is generous enough that an attacker could work through a long password list
 * against a single account without ever hitting it.
 */
const credentialsLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 10,
  standardHeaders: true,
  legacyHeaders: false,
  // Count attempts per account as well as per IP, so a distributed attempt on one
  // address is still throttled.
  keyGenerator: (req) => {
    const email = typeof req.body?.email === "string" ? req.body.email.toLowerCase() : "";
    return `${req.ip ?? "unknown"}|${email}`;
  },
  skipSuccessfulRequests: true,
  message: { error: "TOO_MANY_ATTEMPTS", message: "Too many attempts. Please wait a few minutes and try again." },
});

/** Social sign-in cannot be brute-forced — a token either verifies or it does not — but
 *  the endpoint still triggers outbound JWKS work, so it gets a ceiling of its own. */
const socialLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 30,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: "TOO_MANY_ATTEMPTS", message: "Too many attempts. Please wait a few minutes and try again." },
});

authRouter.post("/signup", credentialsLimiter, validateBody(credentialsSchema), signupHandler);
authRouter.post("/login", credentialsLimiter, validateBody(credentialsSchema), loginHandler);

authRouter.post("/apple", socialLimiter, validateBody(socialSignInSchema), appleSignInHandler);
authRouter.post("/google", socialLimiter, validateBody(socialSignInSchema), googleSignInHandler);

authRouter.get("/me", requireAuth, meHandler);
authRouter.delete("/me", requireAuth, deleteAccountHandler);
