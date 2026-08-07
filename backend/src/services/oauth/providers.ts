import { env } from "../../config/env";
import { VerifiedIdentityToken, verifyIdentityToken } from "./jwks";

/**
 * Both providers are verified the same way — the app performs the sign-in and hands us the
 * resulting identity token, and we check its signature, issuer and audience. Nothing is
 * trusted from the client beyond that token, so a caller cannot claim to be an arbitrary
 * account by posting an email address.
 */

const APPLE_JWKS_URI = "https://appleid.apple.com/auth/keys";
const APPLE_ISSUERS = ["https://appleid.apple.com"];

const GOOGLE_JWKS_URI = "https://www.googleapis.com/oauth2/v3/certs";
const GOOGLE_ISSUERS = ["https://accounts.google.com", "accounts.google.com"];

export async function verifyAppleIdentityToken(token: string): Promise<VerifiedIdentityToken> {
  const verified = await verifyIdentityToken({
    token,
    jwksUri: APPLE_JWKS_URI,
    issuers: APPLE_ISSUERS,
    // The audience is the app's bundle identifier (or Services ID for the web flow).
    audiences: env.appleClientIds,
  });

  // Apple asserts the address it gives us, including its private relay addresses.
  return { ...verified, emailVerified: verified.email ? true : verified.emailVerified };
}

export async function verifyGoogleIdentityToken(token: string): Promise<VerifiedIdentityToken> {
  return verifyIdentityToken({
    token,
    jwksUri: GOOGLE_JWKS_URI,
    issuers: GOOGLE_ISSUERS,
    audiences: env.googleClientIds,
  });
}
