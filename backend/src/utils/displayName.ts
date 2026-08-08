/**
 * A display name that is safe to show to other users.
 *
 * Falls back to the local part of the address rather than the address itself: someone who
 * never set a name should not have their email published to everyone reading a thread —
 * or, now, to everyone browsing a hackathon's teammate roster.
 *
 * Lifted out of comments.service.ts once a second caller appeared. Four surfaces need it
 * (comments, teammates, connections, discussions) and a copy per surface is where the
 * privacy rule above would quietly start to drift.
 */
export function authorNameFor(user: { displayName: string | null; email: string }): string {
  const name = user.displayName?.trim();
  if (name) return name;

  const localPart = user.email.split("@")[0] ?? "Reader";
  return localPart.length > 0 ? localPart : "Reader";
}
