import { prisma } from "../db/prisma";
import { ApiError } from "../types";
import { authorNameFor } from "../utils/displayName";
import { blockedUserIds } from "./moderation.service";
import { notifyRoom, notifyDirectReply } from "./notifications.service";
import { findHackathonById } from "./hackathons/hackathonAggregator";
import { publishToRoom } from "../realtime/hub";

/** Shorter than a comment: a room reads as a conversation, not a comment section. */
export const MAX_POST_LENGTH = 500;

/** How much of the answered message is quoted back. Long enough to recognise, no longer. */
export const MAX_QUOTE_LENGTH = 120;

export interface HackathonPostDTO {
  id: string;
  body: string;
  createdAt: string;
  replyToId: string | null;
  replyToAuthorName: string | null;
  replyToExcerpt: string | null;
  /// Exposed on purpose, unlike CommentDTO which deliberately never leaks a user id. Here
  /// a post has to be able to open its author's profile and be reported against them, and
  /// the id is already the route key for a profile that is public by design.
  authorId: string;
  authorName: string;
  isMine: boolean;
}

/**
 * One room's messages, newest first.
 *
 * Descending like `listComments`, even though the room *reads* oldest-at-top. Returning
 * ascending would make page 1 the oldest page and force the client to page backwards from
 * an unknown end — which means cursor paging, which means abandoning the one paging
 * implementation in this app that has survived a production incident. Reversing thirty
 * items on the client is free.
 */
export async function listPosts(
  externalId: string,
  viewerId: string,
  page: number,
  pageSize: number
): Promise<{ posts: HackathonPostDTO[]; total: number }> {
  // Hidden posts are filtered for everyone; blocked authors only for this viewer.
  const hidden = await blockedUserIds(viewerId);
  const where = {
    externalId,
    hiddenAt: null,
    ...(hidden.size > 0 ? { userId: { notIn: [...hidden] } } : {}),
  };

  const [rows, total] = await Promise.all([
    prisma.hackathonPost.findMany({
      where,
      orderBy: { createdAt: "desc" },
      skip: (page - 1) * pageSize,
      take: pageSize,
      include: { user: { select: { displayName: true, email: true } } },
    }),
    prisma.hackathonPost.count({ where }),
  ]);

  return {
    posts: rows.map((row) => ({
      id: row.id,
      body: row.body,
      createdAt: row.createdAt.toISOString(),
      replyToId: row.replyToId,
      replyToAuthorName: row.replyToAuthorName,
      replyToExcerpt: row.replyToExcerpt,
      authorId: row.userId,
      authorName: authorNameFor(row.user),
      isMine: row.userId === viewerId,
    })),
    total,
  };
}

export async function addPost(
  userId: string,
  externalId: string,
  rawBody: string,
  replyToId: string | null
): Promise<HackathonPostDTO> {
  const body = rawBody.trim();

  if (body.length === 0) {
    throw new ApiError(400, "VALIDATION_ERROR", "A message can't be empty.");
  }
  if (body.length > MAX_POST_LENGTH) {
    throw new ApiError(400, "VALIDATION_ERROR", `A message can't be longer than ${MAX_POST_LENGTH} characters.`);
  }

  // The quoted text is copied in at write time rather than joined on read, so the quote
  // survives the answered message being deleted or hidden. A reply that suddenly quotes
  // nothing is worse than one quoting something no longer in the room.
  let parent: { id: string; userId: string; body: string; authorName: string } | null = null;
  if (replyToId) {
    const found = await prisma.hackathonPost.findFirst({
      where: { id: replyToId, externalId, hiddenAt: null },
      include: { user: { select: { displayName: true, email: true } } },
    });
    // A reply to something that is gone is accepted as a plain message rather than
    // rejected — the reader has already typed it.
    if (found) {
      parent = { id: found.id, userId: found.userId, body: found.body, authorName: authorNameFor(found.user) };
    }
  }

  const row = await prisma.hackathonPost.create({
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

  const title = findHackathonById(externalId)?.title ?? null;

  const dto: HackathonPostDTO = {
    id: row.id,
    body: row.body,
    createdAt: row.createdAt.toISOString(),
    replyToId: row.replyToId,
    replyToAuthorName: row.replyToAuthorName,
    replyToExcerpt: row.replyToExcerpt,
    authorId: row.userId,
    authorName,
    isMine: true,
  };

  // The message itself rather than a nudge: a room is the one place where waiting for a
  // refetch would be felt. `isMine` is corrected per-recipient on the client, which is the
  // one field that cannot be right for everybody in a broadcast.
  publishToRoom(externalId, { type: "message", externalId, post: dto }, userId);

  // Not awaited into the response: the message is already saved, and the fan-out must not
  // make posting feel slower or fail if a notification cannot be written.
  if (parent) {
    // Answered directly, so that person gets a notification of their own — and is left out
    // of the room digest below, or they would be told the same thing twice.
    void notifyDirectReply(externalId, title, userId, authorName, body, row.id, parent.userId);
  }
  void notifyRoom(externalId, title, userId, authorName, body, row.id, parent?.userId ?? null);

  return dto;
}

/**
 * Deletes a post the caller wrote.
 *
 * Scoped by `userId` in the delete itself rather than fetched-then-checked, so there is no
 * window between the two and someone else's id simply matches nothing.
 */
export async function deletePost(userId: string, postId: string): Promise<void> {
  // Read before the delete: the room it belonged to is needed to tell that room about it.
  const existing = await prisma.hackathonPost.findFirst({
    where: { id: postId, userId },
    select: { externalId: true },
  });
  const externalId = existing?.externalId ?? "";

  const result = await prisma.hackathonPost.deleteMany({ where: { id: postId, userId } });

  if (result.count === 0) {
    throw new ApiError(404, "NOT_FOUND", "That message no longer exists.");
  }

  publishToRoom(externalId, { type: "message-deleted", externalId, postId });
}

/** Message counts for a batch of hackathons, so a page of cards can badge in one request. */
export async function countPosts(externalIds: string[]): Promise<Record<string, number>> {
  if (externalIds.length === 0) return {};

  const rows = await prisma.hackathonPost.groupBy({
    by: ["externalId"],
    where: { externalId: { in: externalIds }, hiddenAt: null },
    _count: { _all: true },
  });

  return Object.fromEntries(rows.map((row) => [row.externalId, row._count._all]));
}
