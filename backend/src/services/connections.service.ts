import { Prisma } from "@prisma/client";
import { prisma } from "../db/prisma";
import { ApiError } from "../types";
import { authorNameFor } from "../utils/displayName";
import { canonicalPair, resolveRequestTransition } from "./connectionState";
import { ConnectionState, PublicProfileDTO, toPublicProfile } from "./profiles.service";
import { blockedUserIds, isBlockedBetween } from "./moderation.service";
import { notify, resolveRequestNotification } from "./notifications.service";

export const MAX_MESSAGE_LENGTH = 300;

export interface ConnectionRequestDTO {
  id: string;
  externalId: string;
  hackathonTitle: string | null;
  message: string | null;
  status: string;
  createdAt: string;
  person: PublicProfileDTO;
}

export interface ConnectionDTO {
  id: string;
  externalId: string;
  hackathonTitle: string | null;
  connectedAt: string;
  person: PublicProfileDTO & { contact: { email: string | null; whatsapp: string | null; instagram: string | null } };
}

const profileSelect = {
  userId: true,
  headline: true,
  college: true,
  bio: true,
  achievements: true,
  specialities: true,
  avatarIndex: true,
  user: { select: { displayName: true, email: true } },
} as const;

const contactSelect = {
  ...profileSelect,
  contactEmail: true,
  whatsapp: true,
  instagram: true,
} as const;

/**
 * Which of these people the viewer is connected to, for one hackathon.
 *
 * This is the predicate that gates personal contact details, so it is one query for a whole
 * page and never one per row — an N+1 here would be both slow and, far worse, the kind of
 * code someone later "optimises" by caching.
 */
export async function connectedUserIds(
  viewerId: string,
  candidateIds: string[],
  externalId: string
): Promise<Set<string>> {
  if (candidateIds.length === 0) return new Set();

  const rows = await prisma.connection.findMany({
    where: {
      externalId,
      OR: [
        { userAId: viewerId, userBId: { in: candidateIds } },
        { userBId: viewerId, userAId: { in: candidateIds } },
      ],
    },
    select: { userAId: true, userBId: true },
  });

  return new Set(rows.map((row) => (row.userAId === viewerId ? row.userBId : row.userAId)));
}

/**
 * The state to show against each person on a page, resolved in two queries regardless of
 * page size.
 *
 * A declined outgoing request reports as `pending_outgoing`. That is deliberate: the button
 * then reads "Requested" and stays disabled, which avoids both telling someone they were
 * rejected — which invites retaliation — and offering a tap that can only ever fail.
 */
export async function resolveConnectionStates(
  viewerId: string,
  candidateIds: string[],
  externalId: string
): Promise<Map<string, ConnectionState>> {
  const states = new Map<string, ConnectionState>();
  if (candidateIds.length === 0) return states;

  const [connected, requests] = await Promise.all([
    connectedUserIds(viewerId, candidateIds, externalId),
    prisma.connectionRequest.findMany({
      where: {
        externalId,
        status: { in: ["PENDING", "DECLINED"] },
        OR: [
          { requesterId: viewerId, recipientId: { in: candidateIds } },
          { recipientId: viewerId, requesterId: { in: candidateIds } },
        ],
      },
      select: { requesterId: true, recipientId: true, status: true },
    }),
  ]);

  for (const id of candidateIds) states.set(id, "none");

  for (const row of requests) {
    const other = row.requesterId === viewerId ? row.recipientId : row.requesterId;
    if (row.requesterId === viewerId) {
      states.set(other, "pending_outgoing");
    } else if (row.status === "PENDING") {
      // A request the viewer declined leaves no trace on their side of the roster.
      states.set(other, "pending_incoming");
    }
  }

  // Connected wins over any request row still lying around.
  for (const id of connected) states.set(id, "connected");

  return states;
}

/** The single place a Connection is created, so the pair is always normalised. */
async function createConnection(
  tx: Prisma.TransactionClient,
  a: string,
  b: string,
  externalId: string
): Promise<{ id: string }> {
  const pair = canonicalPair(a, b);
  return tx.connection.upsert({
    where: { userAId_userBId_externalId: { ...pair, externalId } },
    create: { ...pair, externalId },
    update: {},
    select: { id: true },
  });
}

export async function sendRequest(
  requesterId: string,
  recipientId: string,
  externalId: string,
  rawMessage: string | null
): Promise<{ status: "created" | "connected" | "existing" }> {
  if (requesterId === recipientId) {
    throw new ApiError(400, "VALIDATION_ERROR", "You can't connect with yourself.");
  }

  const message = rawMessage?.trim() || null;
  if (message && message.length > MAX_MESSAGE_LENGTH) {
    throw new ApiError(400, "VALIDATION_ERROR", `A message can't be longer than ${MAX_MESSAGE_LENGTH} characters.`);
  }

  const [recipientProfile, blocked] = await Promise.all([
    prisma.userProfile.findUnique({ where: { userId: recipientId }, select: { id: true } }),
    isBlockedBetween(requesterId, recipientId),
  ]);
  // Same 404 either way: a blocked person learns nothing about whether the account exists.
  if (!recipientProfile || blocked) {
    throw new ApiError(404, "NOT_FOUND", "That profile isn't available.");
  }

  return prisma.$transaction(async (tx) => {
    const [forward, reverse, connection] = await Promise.all([
      tx.connectionRequest.findUnique({
        where: { requesterId_recipientId_externalId: { requesterId, recipientId, externalId } },
        select: { status: true },
      }),
      tx.connectionRequest.findUnique({
        where: {
          requesterId_recipientId_externalId: { requesterId: recipientId, recipientId: requesterId, externalId },
        },
        select: { status: true },
      }),
      (async () => {
        const pair = canonicalPair(requesterId, recipientId);
        return tx.connection.findUnique({
          where: { userAId_userBId_externalId: { ...pair, externalId } },
          select: { id: true },
        });
      })(),
    ]);

    const transition = resolveRequestTransition(forward, reverse, connection !== null);

    switch (transition) {
      case "already_connected":
        // Covers the half-applied accept the transition table describes: a request marked
        // ACCEPTED with no Connection behind it. Creating the missing row here is what
        // repairs it, rather than leaving the pair permanently unable to reach each other.
        await createConnection(tx, requesterId, recipientId, externalId);
        throw new ApiError(409, "ALREADY_CONNECTED", "You're already connected for this hackathon.");

      case "declined":
        // Says nothing about who declined or when. Telling someone they were turned down
        // invites exactly the behaviour the decline was for.
        throw new ApiError(409, "REQUEST_DECLINED", "You've already asked to connect with this person.");

      case "idempotent":
        return { status: "existing" as const };

      case "mutual_accept":
        await tx.connectionRequest.updateMany({
          where: { externalId, requesterId: recipientId, recipientId: requesterId, status: "PENDING" },
          data: { status: "ACCEPTED", respondedAt: new Date() },
        });
        await tx.connectionRequest.upsert({
          where: { requesterId_recipientId_externalId: { requesterId, recipientId, externalId } },
          create: { requesterId, recipientId, externalId, message, status: "ACCEPTED", respondedAt: new Date() },
          update: { status: "ACCEPTED", respondedAt: new Date(), message },
        });
        await createConnection(tx, requesterId, recipientId, externalId);
        return { status: "connected" as const };

      case "reopen":
        await tx.connectionRequest.update({
          where: { requesterId_recipientId_externalId: { requesterId, recipientId, externalId } },
          data: { status: "PENDING", message, respondedAt: null, createdAt: new Date() },
        });
        return { status: "created" as const };

      case "create": {
        const created = await tx.connectionRequest.create({
          data: { requesterId, recipientId, externalId, message },
        });
        void notifyRequest(requesterId, recipientId, externalId, message, created.id);
        return { status: "created" as const };
      }
    }
  });
}

/**
 * Accepts a request addressed to the caller.
 *
 * The update is scoped by `recipientId` and `PENDING` rather than fetched and checked, so
 * there is no window between the two and someone else's id simply matches nothing.
 */
export async function acceptRequest(viewerId: string, requestId: string): Promise<void> {
  await prisma.$transaction(async (tx) => {
    const updated = await tx.connectionRequest.updateMany({
      where: { id: requestId, recipientId: viewerId, status: "PENDING" },
      data: { status: "ACCEPTED", respondedAt: new Date() },
    });
    if (updated.count === 0) {
      throw new ApiError(404, "NOT_FOUND", "That request is no longer open.");
    }

    const row = await tx.connectionRequest.findUnique({
      where: { id: requestId },
      select: { requesterId: true, recipientId: true, externalId: true },
    });
    if (!row) throw new ApiError(404, "NOT_FOUND", "That request is no longer open.");

    // Any request the other way is settled too, so an accepted pair never leaves a stale
    // entry sitting in the other person's inbox.
    await tx.connectionRequest.updateMany({
      where: {
        externalId: row.externalId,
        requesterId: row.recipientId,
        recipientId: row.requesterId,
        status: "PENDING",
      },
      data: { status: "ACCEPTED", respondedAt: new Date() },
    });

    const connection = await createConnection(tx, row.requesterId, row.recipientId, row.externalId);
    // The requester is the one waiting to hear; the accepter already knows.
    void notifyAccepted(viewerId, row.requesterId, row.externalId, connection.id);
    // And the accepter's own copy stops asking, showing what they chose instead.
    void resolveRequestNotification(viewerId, requestId, "ACCEPTED");
  });
}

/** Names and titles for a notification, resolved outside the transaction that caused it. */
async function notifyRequest(
  requesterId: string,
  recipientId: string,
  externalId: string,
  message: string | null,
  requestId: string
): Promise<void> {
  const [requester, titles] = await Promise.all([
    prisma.user.findUnique({ where: { id: requesterId }, select: { displayName: true, email: true } }),
    hackathonTitles([externalId]),
  ]);
  if (!requester) return;

  await notify({
    userId: recipientId,
    kind: "CONNECTION_REQUEST",
    dedupeKey: `request:${requestId}`,
    actorId: requesterId,
    externalId,
    hackathonTitle: titles.get(externalId) ?? null,
    detail: message,
    targetId: requestId,
  });
}

async function notifyAccepted(
  accepterId: string,
  requesterId: string,
  externalId: string,
  connectionId: string
): Promise<void> {
  const titles = await hackathonTitles([externalId]);
  await notify({
    userId: requesterId,
    kind: "CONNECTION_ACCEPTED",
    dedupeKey: `accepted:${connectionId}`,
    actorId: accepterId,
    externalId,
    hackathonTitle: titles.get(externalId) ?? null,
    detail: "You can see each other's contact details now",
    targetId: connectionId,
  });
}

export async function declineRequest(viewerId: string, requestId: string): Promise<void> {
  const updated = await prisma.connectionRequest.updateMany({
    where: { id: requestId, recipientId: viewerId, status: "PENDING" },
    data: { status: "DECLINED", respondedAt: new Date() },
  });
  if (updated.count === 0) {
    throw new ApiError(404, "NOT_FOUND", "That request is no longer open.");
  }

  void resolveRequestNotification(viewerId, requestId, "DECLINED");
}

/**
 * Withdraws a request the caller sent.
 *
 * Soft rather than a hard delete: the row has to survive to keep enforcing the unique key,
 * and it is the only audit trail of who asked whom.
 */
export async function withdrawRequest(viewerId: string, requestId: string): Promise<void> {
  const updated = await prisma.connectionRequest.updateMany({
    where: { id: requestId, requesterId: viewerId, status: "PENDING" },
    data: { status: "WITHDRAWN", respondedAt: new Date() },
  });
  if (updated.count === 0) {
    throw new ApiError(404, "NOT_FOUND", "That request is no longer open.");
  }
}

export async function listRequests(
  viewerId: string,
  direction: "incoming" | "outgoing",
  page: number,
  pageSize: number
): Promise<{ requests: ConnectionRequestDTO[]; total: number }> {
  // A blocked person's request must not sit in the inbox, nor theirs show as pending.
  const hidden = await blockedUserIds(viewerId);
  const notHidden = hidden.size > 0 ? { notIn: [...hidden] } : undefined;

  const where: Prisma.ConnectionRequestWhereInput =
    direction === "incoming"
      ? { recipientId: viewerId, status: "PENDING", requesterId: notHidden }
      : // Declined requests never cross the wire to the person who sent them.
        { requesterId: viewerId, status: { in: ["PENDING", "ACCEPTED"] }, recipientId: notHidden };

  const [rows, total] = await Promise.all([
    prisma.connectionRequest.findMany({
      where,
      orderBy: { createdAt: "desc" },
      skip: (page - 1) * pageSize,
      take: pageSize,
      select: {
        id: true,
        externalId: true,
        message: true,
        status: true,
        createdAt: true,
        requester: { select: { profile: { select: profileSelect } } },
        recipient: { select: { profile: { select: profileSelect } } },
      },
    }),
    prisma.connectionRequest.count({ where }),
  ]);

  const titles = await hackathonTitles(rows.map((row) => row.externalId));

  return {
    requests: rows.flatMap((row) => {
      const other = direction === "incoming" ? row.requester.profile : row.recipient.profile;
      if (!other) return [];
      return [
        {
          id: row.id,
          externalId: row.externalId,
          hackathonTitle: titles.get(row.externalId) ?? null,
          message: row.message,
          status: row.status,
          createdAt: row.createdAt.toISOString(),
          person: toPublicProfile(other, direction === "incoming" ? "pending_incoming" : "pending_outgoing"),
        },
      ];
    }),
    total,
  };
}

export async function listConnections(
  viewerId: string,
  page: number,
  pageSize: number
): Promise<{ connections: ConnectionDTO[]; total: number }> {
  // Blocking tears the connection down, so this is belt and braces — but a connection
  // surviving a block would expose contact details, which is the one thing that must not
  // happen quietly.
  const hidden = await blockedUserIds(viewerId);
  const where: Prisma.ConnectionWhereInput =
    hidden.size > 0
      ? {
          OR: [
            { userAId: viewerId, userBId: { notIn: [...hidden] } },
            { userBId: viewerId, userAId: { notIn: [...hidden] } },
          ],
        }
      : { OR: [{ userAId: viewerId }, { userBId: viewerId }] };

  const [rows, total] = await Promise.all([
    prisma.connection.findMany({
      where,
      orderBy: { createdAt: "desc" },
      skip: (page - 1) * pageSize,
      take: pageSize,
      select: { id: true, userAId: true, userBId: true, externalId: true, createdAt: true },
    }),
    prisma.connection.count({ where }),
  ]);

  const otherIds = rows.map((row) => (row.userAId === viewerId ? row.userBId : row.userAId));
  const [profiles, titles] = await Promise.all([
    prisma.userProfile.findMany({ where: { userId: { in: otherIds } }, select: contactSelect }),
    hackathonTitles(rows.map((row) => row.externalId)),
  ]);
  const byUser = new Map(profiles.map((profile) => [profile.userId, profile]));

  return {
    connections: rows.flatMap((row) => {
      const otherId = row.userAId === viewerId ? row.userBId : row.userAId;
      const profile = byUser.get(otherId);
      if (!profile) return [];
      return [
        {
          id: row.id,
          externalId: row.externalId,
          hackathonTitle: titles.get(row.externalId) ?? null,
          connectedAt: row.createdAt.toISOString(),
          person: {
            ...toPublicProfile(profile, "connected"),
            contact: {
              email: profile.contactEmail ?? profile.user.email,
              whatsapp: profile.whatsapp,
              instagram: profile.instagram,
            },
          },
        },
      ];
    }),
    total,
  };
}

/**
 * Ends a connection.
 *
 * Both request rows are declined alongside it, or the other party can simply re-request the
 * moment they notice. Note this stops future sharing only: it cannot un-share a phone number
 * somebody already wrote down, and the client says so.
 */
export async function removeConnection(viewerId: string, connectionId: string): Promise<void> {
  await prisma.$transaction(async (tx) => {
    const row = await tx.connection.findFirst({
      where: { id: connectionId, OR: [{ userAId: viewerId }, { userBId: viewerId }] },
      select: { id: true, userAId: true, userBId: true, externalId: true },
    });
    if (!row) throw new ApiError(404, "NOT_FOUND", "That connection no longer exists.");

    await tx.connection.delete({ where: { id: row.id } });
    await tx.connectionRequest.updateMany({
      where: {
        externalId: row.externalId,
        OR: [
          { requesterId: row.userAId, recipientId: row.userBId },
          { requesterId: row.userBId, recipientId: row.userAId },
        ],
      },
      data: { status: "DECLINED", respondedAt: new Date() },
    });
  });
}

/** How many requests are waiting for an answer, for the tab badge. */
export async function countIncoming(viewerId: string): Promise<number> {
  const hidden = await blockedUserIds(viewerId);
  return prisma.connectionRequest.count({
    where: {
      recipientId: viewerId,
      status: "PENDING",
      // Or the badge would advertise a request the inbox refuses to show.
      ...(hidden.size > 0 ? { requesterId: { notIn: [...hidden] } } : {}),
    },
  });
}

/**
 * Hackathon titles for a set of ids, read from the availability snapshots rather than the
 * live pool so a request still names its hackathon after the listing has aged out.
 */
async function hackathonTitles(externalIds: string[]): Promise<Map<string, string>> {
  const unique = [...new Set(externalIds)];
  if (unique.length === 0) return new Map();

  const rows = await prisma.hackathonAvailability.findMany({
    where: { externalId: { in: unique } },
    distinct: ["externalId"],
    select: { externalId: true, hackathonSnapshot: true },
  });

  const titles = new Map<string, string>();
  for (const row of rows) {
    const snapshot = row.hackathonSnapshot as { title?: string } | null;
    if (snapshot?.title) titles.set(row.externalId, snapshot.title);
  }
  return titles;
}
