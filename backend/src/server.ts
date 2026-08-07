import { createApp } from "./app";
import { env } from "./config/env";
import { warmFeedCache } from "./services/news/warmup";
import { warmVideoCache } from "./services/news/youtubeProvider";
import { logger } from "./utils/logger";

const app = createApp();

app.listen(env.port, () => {
  logger.info(`SwissSig backend listening on http://localhost:${env.port}`);
  // Fills the publisher-feed cache in the background so the first request is fast.
  warmFeedCache();
  // Same for the video rail, which additionally has to resolve every channel handle once.
  warmVideoCache();
});
