import axios from "axios";
import { createPublicKey, KeyObject } from "crypto";
import jwt from "jsonwebtoken";
import { ApiError } from "../../types";

/**
 * Identity-token verification against a provider's published JWKS.
 *
 * Dependency-free on purpose: Node can build a public key straight from a JWK
 * (`createPublicKey({ format: "jwk" })`), and `jsonwebtoken` — already a dependency for
 * our own access tokens — accepts that KeyObject. So there is no need for a JWKS library.
 */

interface JsonWebKey {
  kid: string;
  kty: string;
  alg?: string;
  use?: string;
  n?: string;
  e?: string;
}

interface JwksCacheEntry {
  keys: Map<string, KeyObject>;
  expiresAt: number;
}

/** Providers rotate signing keys slowly; re-fetching per sign-in would be wasteful. */
const JWKS_TTL_MS = 60 * 60 * 1000;
const REQUEST_TIMEOUT_MS = 6000;

const jwksCache = new Map<string, JwksCacheEntry>();

async function loadKeys(jwksUri: string, force = false): Promise<Map<string, KeyObject>> {
  const cached = jwksCache.get(jwksUri);
  if (!force && cached && cached.expiresAt > Date.now()) return cached.keys;

  let payload: { keys?: JsonWebKey[] };
  try {
    const response = await axios.get<{ keys?: JsonWebKey[] }>(jwksUri, { timeout: REQUEST_TIMEOUT_MS });
    payload = response.data;
  } catch {
    // A stale key set still verifies tokens signed by keys we already know about, which
    // is far better than failing every sign-in because the provider blipped.
    if (cached) return cached.keys;
    throw new ApiError(503, "IDENTITY_PROVIDER_UNAVAILABLE", "Could not reach the sign-in provider. Please try again.");
  }

  const keys = new Map<string, KeyObject>();
  for (const jwk of payload.keys ?? []) {
    if (jwk.kty !== "RSA" || !jwk.n || !jwk.e || !jwk.kid) continue;
    try {
      keys.set(jwk.kid, createPublicKey({ key: jwk as never, format: "jwk" }));
    } catch {
      // A key we cannot parse is simply unusable; others in the set still work.
    }
  }

  if (keys.size === 0) {
    throw new ApiError(503, "IDENTITY_PROVIDER_UNAVAILABLE", "The sign-in provider returned no usable keys.");
  }

  jwksCache.set(jwksUri, { keys, expiresAt: Date.now() + JWKS_TTL_MS });
  return keys;
}

async function keyFor(jwksUri: string, kid: string): Promise<KeyObject> {
  const keys = await loadKeys(jwksUri);
  const key = keys.get(kid);
  if (key) return key;

  // Unknown `kid` usually means the provider just rotated keys, so refetch once before
  // rejecting an otherwise valid token.
  const refreshed = await loadKeys(jwksUri, true);
  const rotated = refreshed.get(kid);
  if (rotated) return rotated;

  throw new ApiError(401, "INVALID_IDENTITY_TOKEN", "Sign-in token was not signed by a recognised key.");
}

export interface VerifiedIdentityToken {
  /** Provider's stable subject identifier for this user. */
  sub: string;
  email?: string;
  emailVerified: boolean;
  name?: string;
  picture?: string;
}

export interface VerifyOptions {
  token: string;
  jwksUri: string;
  /** Accepted `iss` values. */
  issuers: string[];
  /** Accepted `aud` values — our own client IDs. Rejecting anything else is what stops a
   *  token minted for a different app from being replayed against this backend. */
  audiences: string[];
}

/** Providers are inconsistent: some send booleans, some send the strings "true"/"false". */
function asBoolean(value: unknown): boolean {
  return value === true || value === "true";
}

function asString(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 ? value : undefined;
}

export async function verifyIdentityToken({
  token,
  jwksUri,
  issuers,
  audiences,
}: VerifyOptions): Promise<VerifiedIdentityToken> {
  // An empty audience list would make jsonwebtoken skip the audience check entirely,
  // which would accept a token minted for any other app. Fail closed instead.
  if (audiences.length === 0 || issuers.length === 0) {
    throw new ApiError(
      500,
      "PROVIDER_NOT_CONFIGURED",
      "This sign-in method is not configured on the server."
    );
  }

  const decoded = jwt.decode(token, { complete: true });
  if (!decoded || typeof decoded === "string" || !decoded.header.kid) {
    throw new ApiError(401, "INVALID_IDENTITY_TOKEN", "Sign-in token is malformed.");
  }
  if (decoded.header.alg !== "RS256") {
    // Pinning the algorithm prevents an attacker downgrading to `none` or to an HMAC
    // verified with a public value.
    throw new ApiError(401, "INVALID_IDENTITY_TOKEN", "Sign-in token uses an unsupported algorithm.");
  }

  const key = await keyFor(jwksUri, decoded.header.kid);

  let claims: jwt.JwtPayload;
  try {
    const verified = jwt.verify(token, key, {
      algorithms: ["RS256"],
      // jsonwebtoken types these as non-empty tuples; both were checked above.
      audience: audiences as [string, ...string[]],
      issuer: issuers as [string, ...string[]],
    });
    if (typeof verified === "string") {
      throw new Error("unexpected string payload");
    }
    claims = verified;
  } catch (err) {
    const message =
      err instanceof jwt.TokenExpiredError
        ? "Sign-in token has expired. Please try again."
        : "Sign-in token could not be verified.";
    throw new ApiError(401, "INVALID_IDENTITY_TOKEN", message);
  }

  const sub = asString(claims.sub);
  if (!sub) {
    throw new ApiError(401, "INVALID_IDENTITY_TOKEN", "Sign-in token is missing a subject.");
  }

  return {
    sub,
    email: asString(claims.email),
    emailVerified: asBoolean((claims as Record<string, unknown>).email_verified),
    name: asString((claims as Record<string, unknown>).name),
    picture: asString((claims as Record<string, unknown>).picture),
  };
}
