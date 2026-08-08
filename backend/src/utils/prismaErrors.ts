import { Prisma } from "@prisma/client";

/**
 * Whether an error is a unique-constraint violation.
 *
 * Used at exactly one site — filing a report, where a repeat is idempotent rather than an
 * error. Everywhere else in this codebase a potential duplicate is written with `upsert`,
 * which has no race to catch.
 *
 * Deliberately not wired into `errorHandler`. Handling P2002 globally would silently change
 * the behaviour of every existing endpoint, several of which currently rely on a unique
 * violation surfacing as a 500 rather than being quietly swallowed.
 */
export function isUniqueViolation(error: unknown): boolean {
  return error instanceof Prisma.PrismaClientKnownRequestError && error.code === "P2002";
}
