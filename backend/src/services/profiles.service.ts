import { prisma } from "../db/prisma";
import { ApiError } from "../types";
import { authorNameFor } from "../utils/displayName";

/**
 * A profile as anyone may see it. Contact keys are *absent*, not null — the client tests
 * `contact != nil` to decide whether to draw the contact block, so "present but empty" must
 * never be representable.
 */
export interface PublicProfileDTO {
  id: string;
  displayName: string;
  avatarIndex: number | null;
  headline: string | null;
  college: string | null;
  bio: string | null;
  achievements: string[];
  specialities: string[];
  /// Resolved against a specific hackathon; "none" until connections ship in stage 3.
  connectionState: ConnectionState;
}

export type ConnectionState = "none" | "pending_outgoing" | "pending_incoming" | "connected";

export interface ContactDetailsDTO {
  email: string | null;
  whatsapp: string | null;
  instagram: string | null;
}

/** What a connected person sees: the public profile plus the details they were given. */
export interface ConnectedProfileDTO extends PublicProfileDTO {
  contact: ContactDetailsDTO;
}

/** The caller's own profile. Contact is always present — it is theirs. */
export interface MyProfileDTO extends PublicProfileDTO {
  contact: ContactDetailsDTO;
  /// Whether this profile is complete enough to appear in a hackathon roster.
  isDiscoverable: boolean;
}

export interface SaveProfileInput {
  displayName?: string;
  headline?: string | null;
  college?: string | null;
  bio?: string | null;
  achievements: string[];
  specialities: string[];
  contactEmail?: string | null;
  whatsapp?: string | null;
  instagram?: string | null;
  avatarIndex?: number | null;
}

/**
 * The two selects are the enforcement mechanism for contact privacy, and the reason it is
 * structural rather than a rule someone has to remember.
 *
 * `publicProfileSelect` physically omits contactEmail/whatsapp/instagram. A mapping mistake
 * downstream cannot leak a column that was never fetched from the database.
 */
const publicProfileSelect = {
  userId: true,
  headline: true,
  college: true,
  bio: true,
  achievements: true,
  specialities: true,
  avatarIndex: true,
  user: { select: { displayName: true, email: true } },
} as const;

const contactProfileSelect = {
  ...publicProfileSelect,
  contactEmail: true,
  whatsapp: true,
  instagram: true,
} as const;

type PublicRow = {
  userId: string;
  headline: string | null;
  college: string | null;
  bio: string | null;
  achievements: string[];
  specialities: string[];
  avatarIndex: number | null;
  user: { displayName: string | null; email: string };
};

type ContactRow = PublicRow & {
  contactEmail: string | null;
  whatsapp: string | null;
  instagram: string | null;
};

export function toPublicProfile(row: PublicRow, connectionState: ConnectionState = "none"): PublicProfileDTO {
  return {
    id: row.userId,
    displayName: authorNameFor(row.user),
    avatarIndex: row.avatarIndex,
    headline: row.headline,
    college: row.college,
    bio: row.bio,
    achievements: row.achievements,
    specialities: row.specialities,
    connectionState,
  };
}

function toContactDetails(row: ContactRow): ContactDetailsDTO {
  return {
    // Falls back to the account address so someone who filled in nothing else is still
    // reachable by the person they just accepted.
    email: row.contactEmail ?? row.user.email,
    whatsapp: row.whatsapp,
    instagram: row.instagram,
  };
}

/**
 * A profile has to say something before it can go in a roster.
 *
 * Requiring somewhere to start a conversation (college or a speciality) *and* a way to have
 * it (any contact channel) is what stops the directory filling with blank cards, which is
 * how a small directory becomes useless.
 */
export function isDiscoverable(row: {
  college: string | null;
  specialities: string[];
  contactEmail: string | null;
  whatsapp: string | null;
  instagram: string | null;
  user: { email: string };
}): boolean {
  const hasSubstance = Boolean(row.college?.trim()) || row.specialities.length > 0;
  // The account address is always a usable channel, so a contact route effectively always
  // exists; the check stays explicit so that stops being true the day it stops being true.
  const hasContact = Boolean(row.contactEmail?.trim() || row.whatsapp?.trim() || row.instagram?.trim() || row.user.email);
  return hasSubstance && hasContact;
}

/**
 * The caller's own profile, returning an empty skeleton rather than 404 when they have not
 * made one yet — the client then has a single code path for "edit my profile".
 */
export async function getMyProfile(userId: string): Promise<MyProfileDTO> {
  const row = await prisma.userProfile.findUnique({ where: { userId }, select: contactProfileSelect });

  if (!row) {
    const user = await prisma.user.findUnique({ where: { id: userId }, select: { displayName: true, email: true } });
    if (!user) throw new ApiError(404, "NOT_FOUND", "That account no longer exists.");

    return {
      id: userId,
      displayName: authorNameFor(user),
      avatarIndex: null,
      headline: null,
      college: null,
      bio: null,
      achievements: [],
      specialities: [],
      connectionState: "none",
      contact: { email: user.email, whatsapp: null, instagram: null },
      isDiscoverable: false,
    };
  }

  return {
    ...toPublicProfile(row),
    contact: toContactDetails(row),
    isDiscoverable: isDiscoverable(row),
  };
}

/**
 * Creates or replaces the caller's profile.
 *
 * `displayName` writes through to `User.displayName` in the same transaction. This is the
 * point where the name the app has only ever kept in UserDefaults finally reaches the
 * server, so it can appear on a roster to somebody else.
 */
export async function saveMyProfile(userId: string, input: SaveProfileInput): Promise<MyProfileDTO> {
  const data = {
    headline: input.headline ?? null,
    college: input.college ?? null,
    bio: input.bio ?? null,
    achievements: input.achievements,
    specialities: input.specialities,
    contactEmail: input.contactEmail ?? null,
    whatsapp: input.whatsapp ?? null,
    instagram: input.instagram ?? null,
    avatarIndex: input.avatarIndex ?? null,
  };

  await prisma.$transaction(async (tx) => {
    if (input.displayName !== undefined) {
      await tx.user.update({ where: { id: userId }, data: { displayName: input.displayName } });
    }
    await tx.userProfile.upsert({
      where: { userId },
      create: { userId, ...data },
      update: data,
    });
  });

  return getMyProfile(userId);
}

/**
 * Someone else's profile.
 *
 * `connectionState` and contact visibility are decided by the caller and passed in, because
 * both depend on the hackathon being viewed — connections are per-hackathon — and this
 * service must not reach into the connections service to find that out.
 */
export async function getProfile(
  targetUserId: string,
  options: { connectionState: ConnectionState; includeContact: boolean }
): Promise<PublicProfileDTO | ConnectedProfileDTO> {
  if (options.includeContact) {
    const row = await prisma.userProfile.findUnique({
      where: { userId: targetUserId },
      select: contactProfileSelect,
    });
    if (!row) throw new ApiError(404, "NOT_FOUND", "That profile isn't available.");
    return { ...toPublicProfile(row, options.connectionState), contact: toContactDetails(row) };
  }

  const row = await prisma.userProfile.findUnique({
    where: { userId: targetUserId },
    select: publicProfileSelect,
  });
  if (!row) throw new ApiError(404, "NOT_FOUND", "That profile isn't available.");
  return toPublicProfile(row, options.connectionState);
}

/** Whether this account may be listed in a roster, checked before marking ready. */
export async function assertDiscoverable(userId: string): Promise<void> {
  const row = await prisma.userProfile.findUnique({
    where: { userId },
    select: {
      college: true,
      specialities: true,
      contactEmail: true,
      whatsapp: true,
      instagram: true,
      user: { select: { email: true } },
    },
  });

  if (!row || !isDiscoverable(row)) {
    throw new ApiError(
      409,
      "PROFILE_INCOMPLETE",
      "Add your college or a speciality to your profile before joining a hackathon's roster."
    );
  }
}
