import bcrypt from "bcrypt";
import { AuthProvider, Prisma } from "@prisma/client";
import { prisma } from "../db/prisma";
import { signAccessToken } from "../utils/jwt";
import { ApiError } from "../types";
import { verifyAppleIdentityToken, verifyGoogleIdentityToken } from "./oauth/providers";

const SALT_ROUNDS = 12;

export interface AuthUser {
  id: string;
  email: string;
  displayName: string | null;
  avatarUrl: string | null;
  emailVerified: boolean;
  /** Sign-in methods attached to this account, so the app can show what is linked. */
  providers: AuthProvider[];
}

export interface AuthResult {
  user: AuthUser;
  accessToken: string;
  expiresIn: number;
}

const userSelect = {
  id: true,
  email: true,
  displayName: true,
  avatarUrl: true,
  emailVerified: true,
  passwordHash: true,
  identities: { select: { provider: true } },
} satisfies Prisma.UserSelect;

type UserRow = Prisma.UserGetPayload<{ select: typeof userSelect }>;

function toAuthUser(user: UserRow): AuthUser {
  const providers = user.identities.map((identity) => identity.provider);
  if (user.passwordHash && !providers.includes(AuthProvider.PASSWORD)) {
    providers.push(AuthProvider.PASSWORD);
  }

  return {
    id: user.id,
    email: user.email,
    displayName: user.displayName,
    avatarUrl: user.avatarUrl,
    emailVerified: user.emailVerified,
    providers,
  };
}

function issue(user: UserRow): AuthResult {
  const { token, expiresIn } = signAccessToken({ sub: user.id, email: user.email });
  return { user: toAuthUser(user), accessToken: token, expiresIn };
}

export async function signup(email: string, password: string, displayName?: string): Promise<AuthResult> {
  const existing = await prisma.user.findUnique({ where: { email } });
  if (existing) {
    throw new ApiError(409, "EMAIL_TAKEN", "An account with this email already exists");
  }

  const passwordHash = await bcrypt.hash(password, SALT_ROUNDS);
  const user = await prisma.user.create({
    data: { email, passwordHash, displayName: displayName ?? null },
    select: userSelect,
  });

  return issue(user);
}

export async function login(email: string, password: string): Promise<AuthResult> {
  const user = await prisma.user.findUnique({ where: { email }, select: userSelect });

  // A missing account and a wrong password are reported identically so this endpoint
  // cannot be used to enumerate which addresses are registered. bcrypt still runs on the
  // missing-account path so the two take comparable time.
  if (!user || !user.passwordHash) {
    await bcrypt.compare(password, "$2b$12$" + "a".repeat(53));
    throw new ApiError(401, "INVALID_CREDENTIALS", "Invalid email or password");
  }

  const matches = await bcrypt.compare(password, user.passwordHash);
  if (!matches) {
    throw new ApiError(401, "INVALID_CREDENTIALS", "Invalid email or password");
  }

  return issue(user);
}

export async function findAuthUser(userId: string): Promise<AuthUser | null> {
  const user = await prisma.user.findUnique({ where: { id: userId }, select: userSelect });
  return user ? toAuthUser(user) : null;
}

export type SocialProvider = Extract<AuthProvider, "APPLE" | "GOOGLE">;

export interface SocialSignInInput {
  provider: SocialProvider;
  identityToken: string;
  /**
   * Apple only returns the user's name on the very first authorization, and never again.
   * The app forwards it then so the account is not left nameless forever.
   */
  fullName?: string;
}

/**
 * Signs a user in through Apple or Google, creating the account on first use.
 *
 * The provider's subject identifier is the identity, not the email address: Apple lets
 * users hide their real address behind a relay and the address it reports can change,
 * so keying on email would eventually strand people out of their own accounts.
 */
export async function signInWithProvider({
  provider,
  identityToken,
  fullName,
}: SocialSignInInput): Promise<AuthResult> {
  const verified =
    provider === AuthProvider.APPLE
      ? await verifyAppleIdentityToken(identityToken)
      : await verifyGoogleIdentityToken(identityToken);

  const existingIdentity = await prisma.authIdentity.findUnique({
    where: { provider_providerUserId: { provider, providerUserId: verified.sub } },
    select: { user: { select: userSelect } },
  });

  if (existingIdentity) {
    // Returning user. Fill in anything we did not have before without overwriting
    // details they may have since edited themselves.
    const user = existingIdentity.user;
    const updates: Prisma.UserUpdateInput = {};
    if (!user.displayName && (fullName ?? verified.name)) updates.displayName = fullName ?? verified.name;
    if (!user.avatarUrl && verified.picture) updates.avatarUrl = verified.picture;
    if (!user.emailVerified && verified.emailVerified) updates.emailVerified = true;

    if (Object.keys(updates).length === 0) return issue(user);

    const refreshed = await prisma.user.update({ where: { id: user.id }, data: updates, select: userSelect });
    return issue(refreshed);
  }

  const email = verified.email;
  if (!email) {
    // Google always sends one. Apple omits it when a returning user re-authorises an app
    // whose original grant was revoked, which we cannot recover from without an address.
    throw new ApiError(
      400,
      "EMAIL_REQUIRED",
      "This sign-in did not provide an email address. Please remove SwissSig from your Apple ID settings and try again, or sign in with email."
    );
  }

  const normalisedEmail = email.trim().toLowerCase();

  // Link to an existing account when the provider has verified the same address, so
  // signing in with Google after registering with a password reaches the same account
  // rather than colliding on the unique email constraint.
  const existingUser = await prisma.user.findUnique({ where: { email: normalisedEmail }, select: userSelect });

  if (existingUser) {
    if (!verified.emailVerified) {
      throw new ApiError(
        409,
        "EMAIL_TAKEN",
        "An account with this email already exists. Sign in with your password to link this method."
      );
    }

    await prisma.authIdentity.create({
      data: { userId: existingUser.id, provider, providerUserId: verified.sub },
    });

    const linked = await prisma.user.update({
      where: { id: existingUser.id },
      data: {
        emailVerified: true,
        displayName: existingUser.displayName ?? fullName ?? verified.name ?? null,
        avatarUrl: existingUser.avatarUrl ?? verified.picture ?? null,
      },
      select: userSelect,
    });
    return issue(linked);
  }

  const created = await prisma.user.create({
    data: {
      email: normalisedEmail,
      displayName: fullName ?? verified.name ?? null,
      avatarUrl: verified.picture ?? null,
      emailVerified: verified.emailVerified,
      identities: { create: { provider, providerUserId: verified.sub } },
    },
    select: userSelect,
  });

  return issue(created);
}

/**
 * Removes the account and everything hanging off it. Saved articles and identities cascade
 * from the User row, so this is a single delete.
 */
export async function deleteAccount(userId: string): Promise<void> {
  try {
    await prisma.user.delete({ where: { id: userId } });
  } catch {
    throw new ApiError(404, "NOT_FOUND", "Account no longer exists");
  }
}
