import cors from "cors";
import express, { Express } from "express";
import helmet from "helmet";
import rateLimit from "express-rate-limit";
import { authRouter } from "./routes/auth.routes";
import { newsRouter } from "./routes/news.routes";
import { savedRouter } from "./routes/saved.routes";
import { videoRouter } from "./routes/video.routes";
import { newsroomRouter } from "./routes/newsroom.routes";
import { commentsRouter } from "./routes/comments.routes";
import { hackathonRouter } from "./routes/hackathon.routes";
import { profilesRouter } from "./routes/profiles.routes";
import { teammatesRouter } from "./routes/teammates.routes";
import { connectionsRouter } from "./routes/connections.routes";
import { discussionsRouter } from "./routes/discussions.routes";
import { moderationRouter } from "./routes/moderation.routes";
import { notificationsRouter } from "./routes/notifications.routes";
import { errorHandler, notFoundHandler } from "./middleware/errorHandler";

/**
 * Reads a client repeats on a timer.
 *
 * These are exempt from the global limiter and carry their own per-user ceiling instead.
 * The global one is per-IP, and two people testing on one wifi would share a budget that a
 * five-second poll drains in minutes. Each pattern is anchored so it cannot match a longer
 * path, and each is a GET — `/counts` is a POST and `/id/<x>` is a DELETE, so neither can
 * slip through.
 */
const POLLED_READS = [
  /^\/api\/discussions\/[^/]+$/,
  /^\/api\/teammates\/[^/]+$/,
];

export function createApp(): Express {
  const app = express();

  // One proxy hop — Caddy terminates TLS in front of this process and forwards over
  // loopback. Without this, `req.ip` is Caddy's address rather than the caller's, and
  // every device on the internet shares a single rate-limit bucket: the limiter would
  // start returning 429 to everyone the moment 300 requests had been made in total.
  //
  // Deliberately `1` and not `true`. Trusting every hop lets a caller spoof
  // `X-Forwarded-For` and mint themselves an unlimited number of fresh buckets, which is
  // no rate limit at all — express-rate-limit rejects that configuration outright.
  app.set("trust proxy", 1);

  app.use(helmet());
  app.use(cors());
  app.use(express.json());
  app.use(
    rateLimit({
      windowMs: 15 * 60 * 1000,
      max: 300,
      standardHeaders: true,
      legacyHeaders: false,
      // Reading a discussion room is polled while the room is open, and this limiter is
      // per-IP: two people testing on one wifi would share the 300 and starve each other
      // within minutes. That path carries its own per-user ceiling in discussions.routes,
      // which is the right shape for something a client repeats on a timer.
      skip: (req) => req.method === "GET" && POLLED_READS.some((pattern) => pattern.test(req.path)),
    })
  );

  app.get("/health", (_req, res) => res.status(200).json({ status: "ok" }));

  app.use("/api/auth", authRouter);
  app.use("/api/news", newsRouter);
  app.use("/api/videos", videoRouter);
  app.use("/api/newsrooms", newsroomRouter);
  app.use("/api/comments", commentsRouter);
  app.use("/api/hackathons", hackathonRouter);
  app.use("/api/saved", savedRouter);
  app.use("/api/profiles", profilesRouter);
  app.use("/api/teammates", teammatesRouter);
  app.use("/api/connections", connectionsRouter);
  app.use("/api/discussions", discussionsRouter);
  app.use("/api/moderation", moderationRouter);
  app.use("/api/notifications", notificationsRouter);

  app.use(notFoundHandler);
  app.use(errorHandler);

  return app;
}
