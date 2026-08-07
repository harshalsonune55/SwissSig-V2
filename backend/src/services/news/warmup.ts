import { logger } from "../../utils/logger";
import { NEWS_TOPICS } from "./feedCatalog";
import { fetchTopicPool } from "./rssProvider";

/**
 * Pulls the publisher feeds in the background at boot so the first reader of the day does
 * not pay for a cold cache. Nothing waits on this: it is a head start, not a dependency,
 * and a failure here only means the first request fills the cache itself.
 */
export function warmFeedCache(): void {
  void (async () => {
    // "top" first, because that is the feed everyone lands on.
    const ordered = ["top", ...NEWS_TOPICS.filter((topic) => topic !== "top")] as typeof NEWS_TOPICS;

    for (const topic of ordered) {
      try {
        const pool = await fetchTopicPool(topic);
        logger.info(`Warmed ${topic} feed: ${pool.length} stories`);
      } catch (err) {
        logger.warn(`Could not warm ${topic} feed`, err instanceof Error ? err.message : err);
      }
    }
  })();
}
