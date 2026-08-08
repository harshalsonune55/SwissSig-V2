import { ReportReason, ReportTargetType } from "@prisma/client";
import { prisma } from "../db/prisma";
import { ApiError } from "../types";
import { authorNameFor } from "../utils/displayName";
import { canonicalPair } from "./connectionState";
import { isUniqueViolation } from "../utils/prismaErrors";

/**
 * How many *distinct* people must report something before it is hidden automatically.
 *
 * Three is low, and that is the intended trade. There is no moderation team here, so the
 * choice is between over-hiding and leaving genuinely abusive content up for days.
 * Over-hiding is recoverable; the other is not. Distinctness is guaranteed by the unique
 * constraint on (reporterId, targetType, targetId) rather than by a query.
 */
const AUTO_HIDE_THRESHOLD = 3;

export interface BlockedUserDTO {
  userId: string;
  displayName: string;
  blockedAt: string;
}

/**
 * Everyone the viewer should not see, in either direction.
 *
 * Called by every read in the feature — roster, profile, discussion, connections, requests.
 * One extra query per read, and deliberately **not cached**: a stale block is a safety bug,
 * and the cost of getting that wrong is far higher than the cost of the query.
 */
export async function blockedUserIds(viewerId: string): Promise<Set<string>> {
  const rows = await prisma.userBlock.findMany({
    where: { OR: [{ blockerId: viewerId }, { blockedId: viewerId }] },
    select: { blockerId: true, blockedId: true },
  });

  return new Set(rows.map((row) => (row.blockerId === viewerId ? row.blockedId : row.blockerId)));
}

/** Whether these two are hidden from each other. */
export async function isBlockedBetween(viewerId: string, otherId: string): Promise<boolean> {
  const row = await prisma.userBlock.findFirst({
    where: {
      OR: [
        { blockerId: viewerId, blockedId: otherId },
        { blockerId: otherId, blockedId: viewerId },
      ],
    },
    select: { id: true },
  });
  return row !== null;
}

/**
 * Blocks someone, and tears down what already exists between them.
 *
 * A block that left a live connection in place would be a block in name only — the other
 * person would keep their contact details listed and could re-request immediately. All of
 * it goes in one transaction.
 */
export async function block(blockerId: string, blockedId: string): Promise<void> {
  if (blockerId === blockedId) {
    throw new ApiError(400, "VALIDATION_ERROR", "You can't block yourself.");
  }

  const target = await prisma.user.findUnique({ where: { id: blockedId }, select: { id: true } });
  if (!target) throw new ApiError(404, "NOT_FOUND", "That account no longer exists.");

  await prisma.$transaction(async (tx) => {
    await tx.userBlock.upsert({
      where: { blockerId_blockedId: { blockerId, blockedId } },
      create: { blockerId, blockedId },
      update: {},
    });

    const pair = canonicalPair(blockerId, blockedId);
    await tx.connection.deleteMany({ where: { userAId: pair.userAId, userBId: pair.userBId } });

    await tx.connectionRequest.updateMany({
      where: {
        OR: [
          { requesterId: blockerId, recipientId: blockedId },
          { requesterId: blockedId, recipientId: blockerId },
        ],
        status: "PENDING",
      },
      data: { status: "DECLINED", respondedAt: new Date() },
    });
  });
}

export async function unblock(blockerId: string, blockedId: string): Promise<void> {
  // Silent when nothing matched: unblocking someone you had not blocked is not an error.
  await prisma.userBlock.deleteMany({ where: { blockerId, blockedId } });
}

export async function listBlocked(blockerId: string): Promise<BlockedUserDTO[]> {
  const rows = await prisma.userBlock.findMany({
    where: { blockerId },
    orderBy: { createdAt: "desc" },
    select: {
      blockedId: true,
      createdAt: true,
      blocked: { select: { displayName: true, email: true } },
    },
  });

  return rows.map((row) => ({
    userId: row.blockedId,
    displayName: authorNameFor(row.blocked),
    blockedAt: row.createdAt.toISOString(),
  }));
}

/**
 * Files a report, and hides the target once enough separate people have.
 *
 * Reporting the same thing twice returns success rather than an error. Telling someone
 * "you already reported this" is fine; erroring at them for trying to flag abuse is not.
 */
export async function report(
  reporterId: string,
  targetType: ReportTargetType,
  targetId: string,
  reason: ReportReason,
  detail: string | null
): Promise<{ reported: true }> {
  await assertTargetExists(targetType, targetId);

  try {
    await prisma.contentReport.create({
      data: { reporterId, targetType, targetId, reason, detail: detail?.trim() || null },
    });
  } catch (error) {
    // The unique constraint firing means they have already reported this. Idempotent.
    if (!isUniqueViolation(error)) throw error;
    return { reported: true };
  }

  if (targetType === "POST") {
    const reports = await prisma.contentReport.count({ where: { targetType: "POST", targetId } });
    if (reports >= AUTO_HIDE_THRESHOLD) {
      // Hidden, not deleted: a report has to remain reviewable after the fact rather than
      // being argued about from nothing.
      await prisma.hackathonPost.updateMany({
        where: { id: targetId, hiddenAt: null },
        data: { hiddenAt: new Date() },
      });
    }
  }

  return { reported: true };
}

async function assertTargetExists(targetType: ReportTargetType, targetId: string): Promise<void> {
  if (targetType === "POST") {
    const row = await prisma.hackathonPost.findUnique({ where: { id: targetId }, select: { id: true } });
    if (!row) throw new ApiError(404, "NOT_FOUND", "That message no longer exists.");
    return;
  }

  const row = await prisma.userProfile.findUnique({ where: { userId: targetId }, select: { id: true } });
  if (!row) throw new ApiError(404, "NOT_FOUND", "That profile isn't available.");
}
