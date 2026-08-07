import jwt from "jsonwebtoken";
import { env } from "../config/env";

const EXPIRES_IN_SECONDS = 7 * 24 * 60 * 60; // 7 days, documented v1 simplification (no refresh flow)

export interface AccessTokenPayload {
  sub: string;
  email: string;
}

export function signAccessToken(payload: AccessTokenPayload): { token: string; expiresIn: number } {
  const token = jwt.sign(payload, env.jwtSecret, { expiresIn: EXPIRES_IN_SECONDS, algorithm: "HS256" });
  return { token, expiresIn: EXPIRES_IN_SECONDS };
}

export function verifyAccessToken(token: string): AccessTokenPayload {
  return jwt.verify(token, env.jwtSecret) as AccessTokenPayload;
}
