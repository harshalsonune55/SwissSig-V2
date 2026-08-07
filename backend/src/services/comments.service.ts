import { prisma } from "../db/prisma";
import { ApiError } from "../types";

/** Long enough for a real opinion, short enough that the sheet stays a comment thread. */
export const MAX_COMMENT_LENGTH = 800;

export interface CommentDTO {
  id: string;
  externalId: string;
  body: string;
  createdAt: string;
  authorName: string;
  /// Lets the client offer "delete" on the reader's own comments without leaking user ids.
  isMine: boolean;
}

/**
 * A display name that is safe to show to other readers.
 *
 * Falls back to the local part of the address rather than the address itself: someone who
 * never set a name should not have their email published to everyone reading the thread.
 */
function authorNameFor(user: { displayName: string | null; email: string }): string {
  const name = user.displayName?.trim();
  if (name) return name;

  const localPart = user.email.split("@")[0] ?? "Reader";
  return localPart.length > 0 ? localPart : "Reader";
}

export async function listComments(
  externalId: string,
  viewerId: string,
  page: number,
  pageSize: number
): Promise<{ comments: CommentDTO[]; total: number }> {
  const [rows, total] = await Promise.all([
    prisma.comment.findMany({
      where: { externalId },
      orderBy: { createdAt: "desc" },
      skip: (page - 1) * pageSize,
      take: pageSize,
      include: { user: { select: { displayName: true, email: true } } },
    }),
    prisma.comment.count({ where: { externalId } }),
  ]);

  return {
    comments: rows.map((row) => ({
      id: row.id,
      externalId: row.externalId,
      body: row.body,
      createdAt: row.createdAt.toISOString(),
      authorName: authorNameFor(row.user),
      isMine: row.userId === viewerId,
    })),
    total,
  };
}

export async function addComment(userId: string, externalId: string, rawBody: string): Promise<CommentDTO> {
  const body = rawBody.trim();

  if (body.length === 0) {
    throw new ApiError(400, "VALIDATION_ERROR", "A comment can't be empty.");
  }
  if (body.length > MAX_COMMENT_LENGTH) {
    throw new ApiError(400, "VALIDATION_ERROR", `A comment can't be longer than ${MAX_COMMENT_LENGTH} characters.`);
  }

  const row = await prisma.comment.create({
    data: { userId, externalId, body },
    include: { user: { select: { displayName: true, email: true } } },
  });

  return {
    id: row.id,
    externalId: row.externalId,
    body: row.body,
    createdAt: row.createdAt.toISOString(),
    authorName: authorNameFor(row.user),
    isMine: true,
  };
}

/**
 * Deletes a comment the caller wrote.
 *
 * Scoped by `userId` in the delete itself rather than fetched-then-checked: that way there
 * is no window between the check and the write, and someone else's id simply matches
 * nothing.
 */
export async function deleteComment(userId: string, commentId: string): Promise<void> {
  const result = await prisma.comment.deleteMany({ where: { id: commentId, userId } });

  if (result.count === 0) {
    throw new ApiError(404, "NOT_FOUND", "That comment no longer exists.");
  }
}

/** Comment counts for a batch of stories, so a feed can badge them in one request. */
export async function countComments(externalIds: string[]): Promise<Record<string, number>> {
  if (externalIds.length === 0) return {};

  const rows = await prisma.comment.groupBy({
    by: ["externalId"],
    where: { externalId: { in: externalIds } },
    _count: { _all: true },
  });

  return Object.fromEntries(rows.map((row) => [row.externalId, row._count._all]));
}
