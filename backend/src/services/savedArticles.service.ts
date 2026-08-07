import { Direction } from "@prisma/client";
import { prisma } from "../db/prisma";
import { ArticleDTO, ApiError } from "../types";

const CAPS: Record<Direction, number> = {
  LIKE: 250,
  DISLIKE: 30,
};

export async function saveArticle(
  userId: string,
  direction: Direction,
  article: ArticleDTO
): Promise<{ saved: true; evicted: string[] }> {
  const cap = CAPS[direction];

  return prisma.$transaction(async (tx) => {
    await tx.savedArticle.upsert({
      where: {
        userId_externalId_direction: {
          userId,
          externalId: article.id,
          direction,
        },
      },
      create: {
        userId,
        externalId: article.id,
        direction,
        articleSnapshot: article as unknown as object,
      },
      update: {
        articleSnapshot: article as unknown as object,
      },
    });

    const overflow = await tx.savedArticle.findMany({
      where: { userId, direction },
      orderBy: { createdAt: "desc" },
      skip: cap,
      select: { id: true, externalId: true },
    });

    if (overflow.length > 0) {
      await tx.savedArticle.deleteMany({
        where: { id: { in: overflow.map((o) => o.id) } },
      });
    }

    return { saved: true as const, evicted: overflow.map((o) => o.externalId) };
  });
}

export async function listSaved(
  userId: string,
  direction: Direction,
  page: number,
  pageSize: number
): Promise<{ articles: (ArticleDTO & { savedAt: string })[]; total: number }> {
  const [rows, total] = await Promise.all([
    prisma.savedArticle.findMany({
      where: { userId, direction },
      orderBy: { createdAt: "desc" },
      skip: (page - 1) * pageSize,
      take: pageSize,
    }),
    prisma.savedArticle.count({ where: { userId, direction } }),
  ]);

  const articles = rows.map((row) => ({
    ...(row.articleSnapshot as unknown as ArticleDTO),
    savedAt: row.createdAt.toISOString(),
  }));

  return { articles, total };
}

export async function deleteSaved(userId: string, direction: Direction, externalId: string): Promise<void> {
  const result = await prisma.savedArticle.deleteMany({
    where: { userId, direction, externalId },
  });

  if (result.count === 0) {
    throw new ApiError(404, "NOT_FOUND", "Saved article not found");
  }
}
