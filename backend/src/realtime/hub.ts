import { IncomingMessage, Server } from "http";
import { Duplex } from "stream";
import { WebSocket, WebSocketServer } from "ws";
import { verifyAccessToken } from "../utils/jwt";
import { logger } from "../utils/logger";

/**
 * The realtime hub: one WebSocket per signed-in device, fanned out by topic.
 *
 * In-process and deliberately so. There is one Node process behind Caddy, so a socket
 * registry in a Map is the whole implementation — no Redis, no pub/sub, nothing to keep in
 * step. The day this runs on two processes that stops being true, and the note below the
 * registry says as much rather than leaving it to be discovered.
 */

interface Client {
  socket: WebSocket;
  userId: string;
  /// Rooms this device is currently reading. Personal messages need no subscription: every
  /// socket is always on its own user topic.
  rooms: Set<string>;
  alive: boolean;
}

/**
 * Every connected socket.
 *
 * A Map keyed by socket, not by user: one person can have the app open on a phone and a
 * simulator, and both must receive.
 */
const clients = new Map<WebSocket, Client>();

/** Sockets that have not answered a ping are closed rather than left to accumulate. */
const HEARTBEAT_MS = 30_000;

export type ServerEvent =
  | { type: "message"; externalId: string; post: unknown }
  | { type: "message-deleted"; externalId: string; postId: string }
  | { type: "notification"; unread: number };

function send(socket: WebSocket, event: ServerEvent): void {
  if (socket.readyState !== WebSocket.OPEN) return;
  try {
    socket.send(JSON.stringify(event));
  } catch {
    // A socket that cannot be written to is about to close; the heartbeat will collect it.
  }
}

/** Everything this person has open, wherever they are. */
export function publishToUser(userId: string, event: ServerEvent): void {
  for (const client of clients.values()) {
    if (client.userId === userId) send(client.socket, event);
  }
}

/**
 * Everyone reading one hackathon's room.
 *
 * `exceptUserId` skips the sender, whose own client already appended the message locally —
 * receiving it back would either duplicate it or make the send feel like it round-tripped.
 */
export function publishToRoom(externalId: string, event: ServerEvent, exceptUserId?: string): void {
  for (const client of clients.values()) {
    if (!client.rooms.has(externalId)) continue;
    if (exceptUserId && client.userId === exceptUserId) continue;
    send(client.socket, event);
  }
}

export function attachRealtime(server: Server): void {
  const wss = new WebSocketServer({ noServer: true });

  // Authenticated on upgrade rather than in a first message, so an unauthenticated socket
  // is never accepted at all — there is no window in which it exists and can send.
  server.on("upgrade", (request: IncomingMessage, socket: Duplex, head: Buffer) => {
    const url = new URL(request.url ?? "/", "http://localhost");
    if (url.pathname !== "/ws") {
      socket.destroy();
      return;
    }

    // The token rides in the query string because browsers cannot set headers on a
    // WebSocket handshake. It is the same short-lived bearer token every request carries,
    // and the connection is TLS-terminated at Caddy, so it is not travelling in clear.
    const token = url.searchParams.get("token");
    if (!token) {
      socket.write("HTTP/1.1 401 Unauthorized\r\n\r\n");
      socket.destroy();
      return;
    }

    let userId: string;
    try {
      userId = verifyAccessToken(token).sub;
    } catch {
      socket.write("HTTP/1.1 401 Unauthorized\r\n\r\n");
      socket.destroy();
      return;
    }

    wss.handleUpgrade(request, socket, head, (ws) => {
      clients.set(ws, { socket: ws, userId, rooms: new Set(), alive: true });

      ws.on("pong", () => {
        const client = clients.get(ws);
        if (client) client.alive = true;
      });

      ws.on("message", (raw) => {
        const client = clients.get(ws);
        if (!client) return;
        try {
          const parsed = JSON.parse(raw.toString()) as { type?: string; externalId?: string };
          if (parsed.type === "join" && parsed.externalId) {
            client.rooms.add(parsed.externalId);
          } else if (parsed.type === "leave" && parsed.externalId) {
            client.rooms.delete(parsed.externalId);
          }
        } catch {
          // Ignore anything that is not a command we know. A client sending nonsense is
          // not a reason to drop a connection that is otherwise fine.
        }
      });

      ws.on("close", () => clients.delete(ws));
      ws.on("error", () => clients.delete(ws));
    });
  });

  // Mobile clients disappear without closing — a phone locked or dropped off wifi leaves a
  // socket that looks open forever. The ping is what actually reclaims them.
  const heartbeat = setInterval(() => {
    for (const [socket, client] of clients) {
      if (!client.alive) {
        socket.terminate();
        clients.delete(socket);
        continue;
      }
      client.alive = false;
      try {
        socket.ping();
      } catch {
        socket.terminate();
        clients.delete(socket);
      }
    }
  }, HEARTBEAT_MS);
  heartbeat.unref();

  logger.info("Realtime hub attached at /ws");
}

/** For diagnostics: how many sockets are currently held. */
export function connectionCount(): number {
  return clients.size;
}
