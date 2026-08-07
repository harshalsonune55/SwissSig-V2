import { NextFunction, Request, Response } from "express";
import { AuthProvider } from "@prisma/client";
import { z } from "zod";
import * as authService from "../services/auth.service";
import { ApiError } from "../types";

export const credentialsSchema = z.object({
  email: z.string().trim().toLowerCase().email(),
  password: z.string().min(8, "Password must be at least 8 characters"),
  displayName: z.string().trim().min(1).max(60).optional(),
});

/**
 * Identity tokens are JWTs, so a length ceiling is safe and stops an oversized body being
 * pushed through signature verification.
 */
export const socialSignInSchema = z.object({
  identityToken: z.string().min(20).max(8192),
  fullName: z.string().trim().min(1).max(120).optional(),
});

export async function signupHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const { email, password, displayName } = req.body as z.infer<typeof credentialsSchema>;
    const result = await authService.signup(email, password, displayName);
    res.status(201).json(result);
  } catch (err) {
    next(err);
  }
}

export async function loginHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const { email, password } = req.body as z.infer<typeof credentialsSchema>;
    const result = await authService.login(email, password);
    res.status(200).json(result);
  } catch (err) {
    next(err);
  }
}

function socialHandler(provider: authService.SocialProvider) {
  return async (req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const { identityToken, fullName } = req.body as z.infer<typeof socialSignInSchema>;
      const result = await authService.signInWithProvider({ provider, identityToken, fullName });
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  };
}

export const appleSignInHandler = socialHandler(AuthProvider.APPLE);
export const googleSignInHandler = socialHandler(AuthProvider.GOOGLE);

/**
 * Restores the signed-in identity when the app reopens. Without this the app had no way to
 * recover the user's email and profile from a stored token, so a wrong password and a
 * cold start both surfaced as "session expired".
 */
export async function meHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const userId = req.userId;
    if (!userId) throw new ApiError(401, "UNAUTHORIZED", "Missing bearer token");

    const user = await authService.findAuthUser(userId);
    if (!user) {
      // The token is valid but the account is gone (deleted on another device).
      throw new ApiError(401, "UNAUTHORIZED", "Account no longer exists");
    }

    res.status(200).json({ user });
  } catch (err) {
    next(err);
  }
}

export async function deleteAccountHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const userId = req.userId;
    if (!userId) throw new ApiError(401, "UNAUTHORIZED", "Missing bearer token");

    await authService.deleteAccount(userId);
    res.status(204).send();
  } catch (err) {
    next(err);
  }
}
