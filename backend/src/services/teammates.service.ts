import { Prisma } from "@prisma/client";
import { prisma } from "../db/prisma";
import { ApiError, HackathonDTO } from "../types";
import { findHackathonById } from "./hackathons/hackathonAggregator";
import { assertDiscoverable, ConnectionState, PublicProfileDTO, toPublicProfile } from "./profiles.service";
import { blockedUserIds } from "./moderation.service";

export const MAX_NOTE_LENGTH = 160;

/** A person on a hackathon's roster: their public profile plus why they're there. */
export interface TeammateDTO extends PublicProfileDTO {
  readyNote: string | null;
  readyAt: string;
}

const rosterProfileSelect = {
  userId: true,
  headline: true,
  college: true,
  bio: true,
  achievements: true,
  specialities: true,
  avatarIndex: true,
  user: { select: { displayName: true, email: true } },
} as const;

/**
 * Marks the caller ready for a hackathon.
 *
 * `upsert` rather than create, so tapping twice is not an error and there is no
 * unique-violation race to handle — the same reasoning `savedArticles.service` uses.
 */
export async function markReady(userId: string, externalId: string, note: string | null): Promise<void> {
  const hackathon = findHackathonById(externalId);
  if (!hackathon) {
    throw new ApiError(404, "HACKATHON_NOT_FOUND", "That hackathon isn't listed any more.");
  }

  // Refuses a blank profile: a roster of empty cards is how a small directory becomes
  // useless. Throws 409 PROFILE_INCOMPLETE, which the client turns into a prompt to edit.
  await assertDiscoverable(userId);

  const trimmed = note?.trim() ?? null;
  if (trimmed && trimmed.length > MAX_NOTE_LENGTH) {
    throw new ApiError(400, "VALIDATION_ERROR", `A note can't be longer than ${MAX_NOTE_LENGTH} characters.`);
  }

  const snapshot = hackathon as unknown as Prisma.InputJsonValue;

  await prisma.hackathonAvailability.upsert({
    where: { userId_externalId: { userId, externalId } },
    create: { userId, externalId, hackathonSnapshot: snapshot, note: trimmed },
    update: { hackathonSnapshot: snapshot, note: trimmed },
  });
}

/**
 * Takes the caller off a roster.
 *
 * Deliberately silent when nothing matched, unlike `deleteComment`. This is a toggle, and
 * un-readying something you were not ready for is not an error worth showing anyone.
 */
export async function unmarkReady(userId: string, externalId: string): Promise<void> {
  await prisma.hackathonAvailability.deleteMany({ where: { userId, externalId } });
}

export async function isReady(userId: string, externalId: string): Promise<boolean> {
  const row = await prisma.hackathonAvailability.findUnique({
    where: { userId_externalId: { userId, externalId } },
    select: { id: true },
  });
  return row !== null;
}

/**
 * Everyone ready for one hackathon, excluding the caller.
 *
 * `connectionState` is resolved by the caller and passed in as a map, because connections
 * are per-hackathon and live in another service. Resolved once for the whole page, never
 * per row.
 */
export async function listTeammates(
  externalId: string,
  viewerId: string,
  page: number,
  pageSize: number,
  resolveStates: (userIds: string[]) => Promise<Map<string, ConnectionState>>
): Promise<{ teammates: TeammateDTO[]; total: number }> {
  // Blocked in either direction: each disappears from the other's roster.
  const hidden = await blockedUserIds(viewerId);

  const where = {
    externalId,
    userId: { notIn: [viewerId, ...hidden] },
    // Someone who cleared their profile after joining should drop off the roster rather
    // than sit there as a blank card.
    user: { profile: { isNot: null } },
  };

  const [rows, total] = await Promise.all([
    prisma.hackathonAvailability.findMany({
      where,
      orderBy: { createdAt: "desc" },
      skip: (page - 1) * pageSize,
      take: pageSize,
      select: {
        userId: true,
        note: true,
        createdAt: true,
        user: { select: { profile: { select: rosterProfileSelect } } },
      },
    }),
    prisma.hackathonAvailability.count({ where }),
  ]);

  const present = rows.filter((row) => row.user.profile !== null);
  const states = await resolveStates(present.map((row) => row.userId));

  return {
    teammates: present.map((row) => ({
      ...toPublicProfile(row.user.profile!, states.get(row.userId) ?? "none"),
      readyNote: row.note,
      readyAt: row.createdAt.toISOString(),
    })),
    total,
  };
}

/**
 * How many people are ready across a batch of hackathons, so a page of cards can badge
 * itself in one request rather than one per card.
 */
export async function countReady(externalIds: string[]): Promise<Record<string, number>> {
  if (externalIds.length === 0) return {};

  const rows = await prisma.hackathonAvailability.groupBy({
    by: ["externalId"],
    where: { externalId: { in: externalIds } },
    _count: { _all: true },
  });

  return Object.fromEntries(rows.map((row) => [row.externalId, row._count._all]));
}

/** The hackathons the caller has put themselves forward for. */
export async function listMyAvailability(userId: string): Promise<HackathonDTO[]> {
  const rows = await prisma.hackathonAvailability.findMany({
    where: { userId },
    orderBy: { createdAt: "desc" },
    select: { hackathonSnapshot: true },
  });

  return rows.map((row) => row.hackathonSnapshot as unknown as HackathonDTO);
}
