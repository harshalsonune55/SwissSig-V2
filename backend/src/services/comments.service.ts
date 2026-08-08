import { prisma } from "../db/prisma";
import { ApiError } from "../types";
import { authorNameFor } from "../utils/displayName";
import { notify } from "./notifications.service";
import { blockedUserIds } from "./moderation.service";

/** Long enough for a real opinion, short enough that the sheet stays a comment thread. */
export const MAX_COMMENT_LENGTH = 800;
/** How much of an answered comment is quoted back. */
export const MAX_QUOTE_LENGTH = 120;

export interface CommentDTO {
  id: string;
  externalId: string;
  body: string;
  createdAt: string;
  authorName: string;
  /// Lets the client offer "delete" on the reader's own comments without leaking user ids.
  isMine: boolean;
  likeCount: number;
  isLiked: boolean;
  replyToId: string | null;
  replyToAuthorName: string | null;
  replyToExcerpt: string | null;
}

export async function listComments(
  externalId: string,
  viewerId: string,
  page: number,
  pageSize: number
): Promise<{ comments: CommentDTO[]; total: number }> {
  const hidden = await blockedUserIds(viewerId);
  const where = {
    externalId,
    ...(hidden.size > 0 ? { userId: { notIn: [...hidden] } } : {}),
  };

  const [rows, total] = await Promise.all([
    prisma.comment.findMany({
      where,
      orderBy: { createdAt: "desc" },
      skip: (page - 1) * pageSize,
      take: pageSize,
      include: {
        user: { select: { displayName: true, email: true } },
        // Counted for everyone, but only the viewer's own like is fetched — one row per
        // comment rather than every like on it.
        _count: { select: { likes: true } },
        likes: { where: { userId: viewerId }, select: { id: true } },
      },
    }),
    prisma.comment.count({ where }),
  ]);

  return {
    comments: rows.map((row) => ({
      id: row.id,
      externalId: row.externalId,
      body: row.body,
      createdAt: row.createdAt.toISOString(),
      authorName: authorNameFor(row.user),
      isMine: row.userId === viewerId,
      likeCount: row._count.likes,
      isLiked: row.likes.length > 0,
      replyToId: row.replyToId,
      replyToAuthorName: row.replyToAuthorName,
      replyToExcerpt: row.replyToExcerpt,
    })),
    total,
  };
}

export async function addComment(
  userId: string,
  externalId: string,
  rawBody: string,
  replyToId: string | null,
  subjectTitle: string | null
): Promise<CommentDTO> {
  const body = rawBody.trim();

  if (body.length === 0) {
    throw new ApiError(400, "VALIDATION_ERROR", "A comment can't be empty.");
  }
  if (body.length > MAX_COMMENT_LENGTH) {
    throw new ApiError(400, "VALIDATION_ERROR", `A comment can't be longer than ${MAX_COMMENT_LENGTH} characters.`);
  }

  // The quote is copied in rather than joined on read, so it survives the answered comment
  // being deleted. Same reasoning as the discussion room.
  let parent: { id: string; userId: string; body: string; authorName: string } | null = null;
  if (replyToId) {
    const found = await prisma.comment.findFirst({
      where: { id: replyToId, externalId },
      include: { user: { select: { displayName: true, email: true } } },
    });
    if (found) {
      parent = { id: found.id, userId: found.userId, body: found.body, authorName: authorNameFor(found.user) };
    }
  }

  const row = await prisma.comment.create({
    data: {
      userId,
      externalId,
      body,
      replyToId: parent?.id ?? null,
      replyToAuthorName: parent?.authorName ?? null,
      replyToExcerpt: parent ? parent.body.slice(0, MAX_QUOTE_LENGTH) : null,
    },
    include: { user: { select: { displayName: true, email: true } } },
  });

  const authorName = authorNameFor(row.user);

  if (parent) {
    // Not awaited: the comment is saved, and telling someone about it must not be able to
    // fail the thing that already happened.
    void notify({
      userId: parent.userId,
      kind: "COMMENT_REPLY",
      // The reply's own id, so every answer is its own notification.
      dedupeKey: `commentreply:${row.id}`,
      actorId: userId,
      externalId,
      hackathonTitle: subjectTitle,
      detail: `${authorName}: ${body.slice(0, 90)}`,
      targetId: row.id,
    });
  }

  return {
    id: row.id,
    externalId: row.externalId,
    body: row.body,
    createdAt: row.createdAt.toISOString(),
    authorName,
    isMine: true,
    likeCount: 0,
    isLiked: false,
    replyToId: row.replyToId,
    replyToAuthorName: row.replyToAuthorName,
    replyToExcerpt: row.replyToExcerpt,
  };
}

/**
 * Likes a comment.
 *
 * An upsert, so a double tap is not an error and there is no unique-violation race — the
 * same shape every other "mark a thing" write in this codebase uses.
 */
export async function likeComment(
  userId: string,
  commentId: string,
  subjectTitle: string | null
): Promise<{ likeCount: number; isLiked: boolean }> {
  const comment = await prisma.comment.findUnique({
    where: { id: commentId },
    select: { id: true, userId: true, body: true, externalId: true },
  });
  if (!comment) throw new ApiError(404, "NOT_FOUND", "That comment no longer exists.");

  const existed = await prisma.commentLike.findUnique({
    where: { commentId_userId: { commentId, userId } },
    select: { id: true },
  });

  await prisma.commentLike.upsert({
    where: { commentId_userId: { commentId, userId } },
    create: { commentId, userId },
    update: {},
  });

  // Only on the first like, or unliking and liking again would re-notify each time.
  if (!existed) {
    const liker = await prisma.user.findUnique({
      where: { id: userId },
      select: { displayName: true, email: true },
    });
    void notify({
      userId: comment.userId,
      kind: "COMMENT_LIKE",
      // Per liker per comment: a second person liking is news, the same person is not.
      dedupeKey: `commentlike:${commentId}:${userId}`,
      actorId: userId,
      externalId: comment.externalId,
      hackathonTitle: subjectTitle,
      detail: `"${comment.body.slice(0, 70)}"`,
      targetId: commentId,
    });
    void liker;
  }

  const likeCount = await prisma.commentLike.count({ where: { commentId } });
  return { likeCount, isLiked: true };
}

export async function unlikeComment(userId: string, commentId: string): Promise<{ likeCount: number; isLiked: boolean }> {
  await prisma.commentLike.deleteMany({ where: { commentId, userId } });
  const likeCount = await prisma.commentLike.count({ where: { commentId } });
  return { likeCount, isLiked: false };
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
