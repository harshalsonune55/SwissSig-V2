import { createApp } from "./app";
import { env } from "./config/env";
import { warmFeedCache } from "./services/news/warmup";
import { warmVideoCache } from "./services/news/youtubeProvider";
import { sweepDeadlines } from "./services/notifications.service";
import { logger } from "./utils/logger";

const app = createApp();

/**
 * How often to look for hackathons about to close.
 *
 * A plain interval in the web process rather than a queue or a cron container: there is one
 * process, the sweep is a single indexed read plus a handful of upserts, and the warning is
 * deduped per person per hackathon so running it more often than needed costs nothing and
 * changes nothing. Anything heavier would be infrastructure this does not earn.
 */
const DEADLINE_SWEEP_MS = 6 * 60 * 60 * 1000;

async function runDeadlineSweep(): Promise<void> {
  try {
    const sent = await sweepDeadlines();
    if (sent > 0) logger.info(`Deadline sweep: ${sent} notification(s)`);
  } catch (error) {
    // A failed sweep must not take the process down; the next one is six hours away.
    logger.warn("Deadline sweep failed", error);
  }
}

app.listen(env.port, () => {
  logger.info(`SwissSig backend listening on http://localhost:${env.port}`);
  // Fills the publisher-feed cache in the background so the first request is fast.
  warmFeedCache();
  // Same for the video rail, which additionally has to resolve every channel handle once.
  warmVideoCache();

  void runDeadlineSweep();
  // `unref` so the timer never holds the process open on shutdown.
  setInterval(() => void runDeadlineSweep(), DEADLINE_SWEEP_MS).unref();
});
