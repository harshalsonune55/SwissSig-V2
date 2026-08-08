import { NotificationKind, Prisma } from "@prisma/client";
import { prisma } from "../db/prisma";
import { authorNameFor } from "../utils/displayName";
import { blockedUserIds } from "./moderation.service";
import { publishToUser } from "../realtime/hub";

export interface NotificationDTO {
  id: string;
  kind: string;
  actorId: string | null;
  actorName: string | null;
  actorAvatarIndex: number | null;
  externalId: string | null;
  /// The hackathon or the story this concerns. Stored as `hackathonTitle` because that
  /// is all it ever held; the column is left alone rather than renamed under live data.
  subjectTitle: string | null;
  detail: string | null;
  targetId: string | null;
  resolution: string | null;
  isRead: boolean;
  createdAt: string;
}

/** How close a deadline has to be before it is worth interrupting someone about. */
const DEADLINE_WARNING_DAYS = 3;
/** Ceiling on how many people one message notifies, so a large room cannot stall a post. */
const REPLY_FANOUT_LIMIT = 100;

interface NotificationInput {
  userId: string;
  kind: NotificationKind;
  dedupeKey: string;
  actorId?: string | null;
  externalId?: string | null;
  hackathonTitle?: string | null;
  detail?: string | null;
  targetId?: string | null;
}

/**
 * Records a notification, or refreshes the one already standing for the same thing.
 *
 * An upsert rather than a create: `dedupeKey` is what collapses "five more messages in this
 * room today" into one row, and refreshing `createdAt` and clearing `readAt` is what floats
 * it back to the top when something new happens.
 *
 * Deliberately swallows its own failures. Every caller is a user action that has already
 * succeeded — a message posted, a request sent — and none of them should fail because a
 * notification could not be written.
 */
export async function notify(input: NotificationInput): Promise<void> {
  // Nobody needs telling about their own doing.
  if (input.actorId && input.actorId === input.userId) return;

  const data = {
    kind: input.kind,
    actorId: input.actorId ?? null,
    externalId: input.externalId ?? null,
    hackathonTitle: input.hackathonTitle ?? null,
    detail: input.detail ?? null,
    targetId: input.targetId ?? null,
  };

  try {
    await prisma.notification.upsert({
      where: { userId_dedupeKey: { userId: input.userId, dedupeKey: input.dedupeKey } },
      create: { userId: input.userId, dedupeKey: input.dedupeKey, ...data },
      update: { ...data, createdAt: new Date(), readAt: null },
    });

    // A nudge carrying the new count, not the notification itself. The client refetches,
    // which keeps one shape of the DTO rather than a second one built here that would have
    // to be kept in step with the endpoint's.
    publishToUser(input.userId, { type: "notification", unread: await unreadCount(input.userId) });
  } catch {
    // Non-fatal by design; see above.
  }
}

/** Everyone who has spoken in a room, who should hear that somebody else has. */
export async function notifyRoom(
  externalId: string,
  liveTitle: string | null,
  actorId: string,
  actorName: string,
  excerpt: string,
  postId: string,
  /// Already told directly, so left out of the digest rather than told twice.
  answeredUserId: string | null = null
): Promise<void> {
  // The aggregator's pool is empty until something has asked it for a page, so a title
  // taken only from there comes back blank on a freshly started process. Availability
  // snapshots are written at the moment somebody joins a roster and outlive the pool.
  const hackathonTitle = liveTitle ?? (await snapshotTitle(externalId));
  const excluded = [actorId, ...(answeredUserId ? [answeredUserId] : [])];
  const participants = await prisma.hackathonPost.findMany({
    where: { externalId, hiddenAt: null, userId: { notIn: excluded } },
    distinct: ["userId"],
    select: { userId: true },
    take: REPLY_FANOUT_LIMIT,
  });
  if (participants.length === 0) return;

  const hidden = await blockedUserIds(actorId);
  // One row per person per room per day — see the dedupeKey note on the model.
  const day = new Date().toISOString().slice(0, 10);

  await Promise.all(
    participants
      .filter((row) => !hidden.has(row.userId))
      .map((row) =>
        notify({
          userId: row.userId,
          kind: "DISCUSSION_REPLY",
          dedupeKey: `reply:${externalId}:${day}`,
          actorId,
          externalId,
          hackathonTitle,
          detail: `${actorName}: ${excerpt.slice(0, 90)}`,
          targetId: postId,
        })
      )
  );
}

/** A hackathon's title as recorded when somebody joined its roster. */
async function snapshotTitle(externalId: string): Promise<string | null> {
  const row = await prisma.hackathonAvailability.findFirst({
    where: { externalId },
    select: { hackathonSnapshot: true },
  });
  const snapshot = row?.hackathonSnapshot as { title?: string } | null;
  return snapshot?.title ?? null;
}

/**
 * Tells someone their message was answered.
 *
 * Deliberately not folded into the room digest. A digest says "there is activity here" and
 * is collapsed to one a day; being replied to is addressed at you, and one per reply is the
 * point of it. The dedupe key is the reply's own id, so nothing collapses.
 */
export async function notifyDirectReply(
  externalId: string,
  liveTitle: string | null,
  actorId: string,
  actorName: string,
  excerpt: string,
  postId: string,
  answeredUserId: string
): Promise<void> {
  // Answering yourself is not news. `notify` guards this too; stopping here saves the work.
  if (answeredUserId === actorId) return;

  const hidden = await blockedUserIds(actorId);
  if (hidden.has(answeredUserId)) return;

  await notify({
    userId: answeredUserId,
    kind: "DISCUSSION_REPLY_TO_YOU",
    dedupeKey: `replyto:${postId}`,
    actorId,
    externalId,
    hackathonTitle: liveTitle ?? (await snapshotTitle(externalId)),
    detail: `${actorName}: ${excerpt.slice(0, 90)}`,
    targetId: postId,
  });
}

export async function listNotifications(
  userId: string,
  page: number,
  pageSize: number
): Promise<{ notifications: NotificationDTO[]; total: number; unread: number }> {
  const hidden = await blockedUserIds(userId);
  const where: Prisma.NotificationWhereInput = {
    userId,
    // A blocked person's activity stops surfacing here too, or blocking would be visibly
    // incomplete the moment they posted.
    ...(hidden.size > 0 ? { OR: [{ actorId: null }, { actorId: { notIn: [...hidden] } }] } : {}),
  };

  const [rows, total, unread] = await Promise.all([
    prisma.notification.findMany({
      where,
      orderBy: { createdAt: "desc" },
      skip: (page - 1) * pageSize,
      take: pageSize,
      include: {
        actor: { select: { displayName: true, email: true, profile: { select: { avatarIndex: true } } } },
      },
    }),
    prisma.notification.count({ where }),
    prisma.notification.count({ where: { ...where, readAt: null } }),
  ]);

  return {
    notifications: rows.map((row) => ({
      id: row.id,
      kind: row.kind,
      actorId: row.actorId,
      actorName: row.actor ? authorNameFor(row.actor) : null,
      actorAvatarIndex: row.actor?.profile?.avatarIndex ?? null,
      externalId: row.externalId,
      subjectTitle: row.hackathonTitle,
      detail: row.detail,
      targetId: row.targetId,
      resolution: row.resolution,
      isRead: row.readAt !== null,
      createdAt: row.createdAt.toISOString(),
    })),
    total,
    unread,
  };
}

/**
 * Records what the reader did with a request, on their own copy of the notification.
 *
 * Also marks it read: answering something is a stronger signal of having seen it than
 * scrolling past it ever was.
 */
export async function resolveRequestNotification(
  userId: string,
  requestId: string,
  resolution: "ACCEPTED" | "DECLINED"
): Promise<void> {
  try {
    await prisma.notification.updateMany({
      where: { userId, dedupeKey: `request:${requestId}` },
      data: {
        resolution,
        readAt: new Date(),
        detail: resolution === "ACCEPTED" ? "You can see each other's contact details now" : null,
      },
    });
  } catch {
    // The request itself already succeeded; this is bookkeeping.
  }
}

export async function markAllRead(userId: string): Promise<void> {
  await prisma.notification.updateMany({
    where: { userId, readAt: null },
    data: { readAt: new Date() },
  });
}

export async function unreadCount(userId: string): Promise<number> {
  return prisma.notification.count({ where: { userId, readAt: null } });
}

/**
 * Days until a hackathon closes, from the listing snapshot.
 *
 * The same strictness the client applies, and for the same reason: Devpost sends a real
 * countdown, Unstop sends nothing, and Devfolio reuses `timeLeft` for its tagline. Anything
 * that is not plainly a duration is treated as no deadline, or people would be told that
 * "Build the future of onchain finance" closes in three days.
 */
export function daysRemaining(timeLeft: unknown): number | null {
  if (typeof timeLeft !== "string") return null;
  const match = timeLeft
    .trim()
    .toLowerCase()
    .match(/^(?:about\s+|almost\s+|less\s+than\s+|over\s+)?(\d+|an?)\s+(second|minute|hour|day|week|month)s?(?:\s+(?:left|remaining|to\s+go))?$/);
  if (!match) return null;

  const amount = Number.parseInt(match[1], 10);
  const count = Number.isNaN(amount) ? 1 : amount;

  switch (match[2]) {
    case "month": return count * 30;
    case "week": return count * 7;
    case "day": return count;
    default: return 0;
  }
}

/**
 * Tells people their hackathon is closing.
 *
 * Only reaches those on a roster, because that is the only server-side record of caring
 * about a hackathon — likes live in UserDefaults on the device and the server has never
 * seen them. Worth knowing rather than working around: a like cannot trigger a deadline
 * warning until likes are stored server-side.
 */
export async function sweepDeadlines(): Promise<number> {
  const rows = await prisma.hackathonAvailability.findMany({
    select: { userId: true, externalId: true, hackathonSnapshot: true },
  });

  let sent = 0;
  for (const row of rows) {
    const snapshot = row.hackathonSnapshot as { title?: string; timeLeft?: string } | null;
    const days = daysRemaining(snapshot?.timeLeft);
    if (days === null || days > DEADLINE_WARNING_DAYS) continue;

    await notify({
      userId: row.userId,
      kind: "HACKATHON_DEADLINE",
      // No date in the key: one warning per hackathon, ever, not one a day for three days.
      dedupeKey: `deadline:${row.externalId}`,
      externalId: row.externalId,
      hackathonTitle: snapshot?.title ?? null,
      detail: days <= 0 ? "Closes today" : days === 1 ? "1 day left" : `${days} days left`,
      targetId: row.externalId,
    });
    sent += 1;
  }

  return sent;
}
