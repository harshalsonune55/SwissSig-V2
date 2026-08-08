import { ConnectionStatus } from "@prisma/client";

/**
 * What sending a connection request should do, given what already exists between two people
 * for one hackathon.
 *
 * Extracted as a pure function on purpose. This is the only genuinely intricate logic in the
 * feature — eleven branches, several of which are easy to get subtly wrong in ways that are
 * invisible until two real people hit them — and there is no test database in this project.
 * Keeping the decision separate from the writing means the whole table can be covered by
 * table tests that need nothing but the function.
 */
export type RequestTransition =
  /// No prior row: create a PENDING request.
  | "create"
  /// The sender withdrew before; flip the existing row back to PENDING.
  | "reopen"
  /// They already have a request open. Return it rather than erroring — a double tap on
  /// "Connect" must not read as a failure.
  | "idempotent"
  /// The other person had already asked. Accept both sides and connect them.
  | "mutual_accept"
  /// Already connected for this hackathon.
  | "already_connected"
  /// The recipient turned this sender down here. Refused, without saying why.
  | "declined";

export interface ExistingRequest {
  status: ConnectionStatus;
}

/**
 * @param forward  the caller's own earlier request to this person, for this hackathon
 * @param reverse  this person's request to the caller, for this hackathon
 * @param connected whether a Connection row already exists for the pair and hackathon
 */
export function resolveRequestTransition(
  forward: ExistingRequest | null,
  reverse: ExistingRequest | null,
  connected: boolean
): RequestTransition {
  // Checked before anything else: a Connection is the authoritative fact, and if one exists
  // the state of either request row is history.
  if (connected) return "already_connected";

  // The other person asked first and is still waiting. Asking back is agreement, so this
  // completes the handshake rather than queueing a second request nobody needs to answer.
  if (reverse?.status === "PENDING") return "mutual_accept";

  if (forward) {
    switch (forward.status) {
      case "PENDING":
        return "idempotent";
      case "ACCEPTED":
        // The request says accepted but no Connection exists — a half-applied accept, from
        // a transaction that failed between the two writes. Treat it as connected and let
        // the caller reconcile by creating the missing row.
        return "already_connected";
      case "DECLINED":
        return "declined";
      case "WITHDRAWN":
        return "reopen";
    }
  }

  // Note what is deliberately *not* here: a DECLINED reverse row. That means the caller
  // once turned this person down and has now changed their mind, which is allowed — it is
  // their own earlier decision, not a rejection of them.
  return "create";
}

/**
 * Orders a pair of user ids so the same two people always produce the same row.
 *
 * Connections are undirected but Postgres cannot express "unique unordered pair" in a form
 * Prisma can declare, so this is the enforcement. Every write of a Connection must go
 * through it or the uniqueness guarantee is silently void.
 */
export function canonicalPair(a: string, b: string): { userAId: string; userBId: string } {
  return a < b ? { userAId: a, userBId: b } : { userAId: b, userBId: a };
}
