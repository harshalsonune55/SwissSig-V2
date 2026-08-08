import { prisma } from "../db/prisma";
import { ApiError } from "../types";
import { authorNameFor } from "../utils/displayName";
import { blockedUserIds } from "./moderation.service";
import { notifyRoom } from "./notifications.service";
import { findHackathonById } from "./hackathons/hackathonAggregator";

/** Shorter than a comment: a room reads as a conversation, not a comment section. */
export const MAX_POST_LENGTH = 500;

export interface HackathonPostDTO {
  id: string;
  body: string;
  createdAt: string;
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
      authorId: row.userId,
      authorName: authorNameFor(row.user),
      isMine: row.userId === viewerId,
    })),
    total,
  };
}

export async function addPost(userId: string, externalId: string, rawBody: string): Promise<HackathonPostDTO> {
  const body = rawBody.trim();

  if (body.length === 0) {
    throw new ApiError(400, "VALIDATION_ERROR", "A message can't be empty.");
  }
  if (body.length > MAX_POST_LENGTH) {
    throw new ApiError(400, "VALIDATION_ERROR", `A message can't be longer than ${MAX_POST_LENGTH} characters.`);
  }

  const row = await prisma.hackathonPost.create({
    data: { userId, externalId, body },
    include: { user: { select: { displayName: true, email: true } } },
  });

  const authorName = authorNameFor(row.user);

  // Not awaited into the response: the message is already saved, and the fan-out must not
  // make posting feel slower or fail if a notification cannot be written.
  void notifyRoom(externalId, findHackathonById(externalId)?.title ?? null, userId, authorName, body, row.id);

  return {
    id: row.id,
    body: row.body,
    createdAt: row.createdAt.toISOString(),
    authorId: row.userId,
    authorName,
    isMine: true,
  };
}

/**
 * Deletes a post the caller wrote.
 *
 * Scoped by `userId` in the delete itself rather than fetched-then-checked, so there is no
 * window between the two and someone else's id simply matches nothing.
 */
export async function deletePost(userId: string, postId: string): Promise<void> {
  const result = await prisma.hackathonPost.deleteMany({ where: { id: postId, userId } });

  if (result.count === 0) {
    throw new ApiError(404, "NOT_FOUND", "That message no longer exists.");
  }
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
