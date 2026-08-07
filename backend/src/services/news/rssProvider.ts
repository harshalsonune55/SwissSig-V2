import axios from "axios";
import { createHash } from "crypto";
import { ArticleDTO } from "../../types";
import { logger } from "../../utils/logger";
import { FeedSource, NewsTopic, localSourcesFor, sourcesFor } from "./feedCatalog";
import { parseFeed, RawFeedItem } from "./rssParser";

export function articleIdFor(url: string): string {
  return createHash("sha256").update(url).digest("hex");
}

/** Feeds are polled no more often than this; publishers post far slower than readers page. */
const SOURCE_TTL_MS = 10 * 60 * 1000;
/** A source that failed is not retried immediately — usually it is down, not flaky. */
const SOURCE_FAILURE_TTL_MS = 5 * 60 * 1000;
/** The assembled, sorted pool for a (topic, country) pair. */
const POOL_TTL_MS = 5 * 60 * 1000;
/**
 * Fetches go out in waves rather than all at once, but the wave has to be wide enough that
 * a topic's sources resolve in one or two rounds — with a narrow wave the first reader
 * waits for several sequential rounds of network timeouts before seeing anything.
 */
const FETCH_CONCURRENCY = 12;
/** Kept short deliberately: one slow publisher must not hold up the whole first page. */
const REQUEST_TIMEOUT_MS = 6000;

/** Some publishers reject requests without a browser-shaped user agent. */
const USER_AGENT = "Mozilla/5.0 (compatible; SwissSig/1.0; +https://swisssig.app)";

interface CacheEntry<T> {
  value: T;
  expiresAt: number;
}

const sourceCache = new Map<string, CacheEntry<ArticleDTO[]>>();
const poolCache = new Map<string, CacheEntry<ArticleDTO[]>>();
/** Prevents a burst of readers from firing the same upstream fetch many times over. */
const inFlight = new Map<string, Promise<ArticleDTO[]>>();

/**
 * The last non-empty pool for each key, kept without expiry. If the server loses network
 * access every source resolves empty, and yesterday's briefing is a far better answer for
 * the reader than an error screen.
 */
const lastGoodPool = new Map<string, ArticleDTO[]>();

function rememberPool(key: string, pool: ArticleDTO[]): ArticleDTO[] {
  if (pool.length > 0) {
    lastGoodPool.set(key, pool);
    return pool;
  }
  return lastGoodPool.get(key) ?? pool;
}

function cacheGet<T>(cache: Map<string, CacheEntry<T>>, key: string): T | undefined {
  const entry = cache.get(key);
  if (!entry) return undefined;
  if (entry.expiresAt < Date.now()) {
    cache.delete(key);
    return undefined;
  }
  return entry.value;
}

function cacheSet<T>(cache: Map<string, CacheEntry<T>>, key: string, value: T, ttl: number): void {
  cache.set(key, { value, expiresAt: Date.now() + ttl });
}

function toArticle(item: RawFeedItem, source: FeedSource): ArticleDTO {
  return {
    id: articleIdFor(item.link),
    title: item.title,
    description: item.description,
    url: item.link,
    urlToImage: item.imageUrl,
    sourceName: source.publisher,
    author: item.author,
    publishedAt: item.publishedAt ?? new Date().toISOString(),
  };
}

/**
 * The feed is a deck of image-led cards, so a story with no photo renders as a grey
 * placeholder that reads like a broken card rather than a design choice. Dropping those
 * items here means every pool assembled below is already image-complete, and no client
 * has to filter them a second time.
 */
function hasUsableImage(article: ArticleDTO): boolean {
  return typeof article.urlToImage === "string" && article.urlToImage.trim().length > 0;
}

async function fetchSource(source: FeedSource): Promise<ArticleDTO[]> {
  const cached = cacheGet(sourceCache, source.url);
  if (cached) return cached;

  const pending = inFlight.get(source.url);
  if (pending) return pending;

  const request = (async (): Promise<ArticleDTO[]> => {
    try {
      const response = await axios.get<string>(source.url, {
        timeout: REQUEST_TIMEOUT_MS,
        responseType: "text",
        // Some feeds answer 403 to unknown agents and some redirect between hosts.
        headers: { "User-Agent": USER_AGENT, Accept: "application/rss+xml, application/xml, text/xml, */*" },
        maxRedirects: 3,
        // Axios would otherwise try to JSON.parse an XML body.
        transformResponse: [(data) => data],
      });

      const articles = parseFeed(response.data).map((item) => toArticle(item, source)).filter(hasUsableImage);
      cacheSet(sourceCache, source.url, articles, SOURCE_TTL_MS);
      return articles;
    } catch (err) {
      // One dead publisher must never take the feed down: the pool is assembled from
      // whatever answered, so this resolves empty instead of throwing.
      logger.warn(`RSS source unavailable: ${source.url}`, err instanceof Error ? err.message : err);
      cacheSet(sourceCache, source.url, [], SOURCE_FAILURE_TTL_MS);
      return [];
    } finally {
      inFlight.delete(source.url);
    }
  })();

  inFlight.set(source.url, request);
  return request;
}

async function fetchAll(sources: FeedSource[]): Promise<ArticleDTO[]> {
  const collected: ArticleDTO[] = [];
  for (let i = 0; i < sources.length; i += FETCH_CONCURRENCY) {
    const wave = sources.slice(i, i + FETCH_CONCURRENCY);
    const results = await Promise.all(wave.map(fetchSource));
    for (const articles of results) collected.push(...articles);
  }
  return collected;
}

/**
 * Two publishers running the same wire story are the same story to the reader. URL
 * identity catches syndication; the normalised headline catches the rest.
 */
function dedupe(articles: ArticleDTO[]): ArticleDTO[] {
  const seenIds = new Set<string>();
  const seenTitles = new Set<string>();
  const out: ArticleDTO[] = [];

  for (const article of articles) {
    const titleKey = article.title
      .toLowerCase()
      .replace(/[^a-z0-9 ]/g, "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 90);

    if (seenIds.has(article.id) || (titleKey.length > 20 && seenTitles.has(titleKey))) continue;

    seenIds.add(article.id);
    if (titleKey.length > 20) seenTitles.add(titleKey);
    out.push(article);
  }

  return out;
}

/**
 * Strict recency ordering would front-load whichever publisher posts most often. Bucketing
 * by hour and round-robining publishers inside each bucket keeps the feed fresh while
 * still mixing sources, which is what makes it read like an edited briefing.
 */
function interleaveByPublisher(articles: ArticleDTO[]): ArticleDTO[] {
  const byHour = new Map<number, ArticleDTO[]>();

  for (const article of articles) {
    const hour = Math.floor(new Date(article.publishedAt).getTime() / (60 * 60 * 1000));
    const bucket = byHour.get(hour);
    if (bucket) bucket.push(article);
    else byHour.set(hour, [article]);
  }

  const hours = [...byHour.keys()].sort((a, b) => b - a);
  const out: ArticleDTO[] = [];

  for (const hour of hours) {
    const bucket = byHour.get(hour) ?? [];
    const queues = new Map<string, ArticleDTO[]>();
    for (const article of bucket) {
      const key = article.sourceName ?? "unknown";
      const queue = queues.get(key);
      if (queue) queue.push(article);
      else queues.set(key, [article]);
    }

    const lists = [...queues.values()];
    let placed = 0;
    for (let round = 0; placed < bucket.length; round += 1) {
      for (const list of lists) {
        if (round < list.length) {
          out.push(list[round]);
          placed += 1;
        }
      }
    }
  }

  return out;
}

/**
 * Every article currently available for a topic, ordered as the reader should meet them.
 * Paging is a slice of this rather than an upstream request per page, because RSS feeds
 * have no page parameter — they hand over their whole current window at once.
 */
/**
 * Local coverage first, then everything else.
 *
 * `sourcesFor` already returns the reader's own publishers ahead of the rest, but
 * `interleaveByPublisher` then re-sorts the combined articles into hour buckets by
 * publication time — which silently undid that ordering and scattered a UAE reader's
 * Gulf News stories somewhere among the international wires. Ordering the two groups
 * independently and concatenating is what actually puts local news at the front.
 */
async function assembleLocalFirst(sources: FeedSource[], country?: string): Promise<ArticleDTO[]> {
  if (!country) return interleaveByPublisher(dedupe(await fetchAll(sources)));

  const local = sources.filter((source) => source.countries?.includes(country));
  const rest = sources.filter((source) => !source.countries?.includes(country));
  if (local.length === 0) return interleaveByPublisher(dedupe(await fetchAll(rest)));

  const [localArticles, restArticles] = await Promise.all([fetchAll(local), fetchAll(rest)]);
  // The outer dedupe drops a wire story already carried by a local publisher, keeping
  // the local copy because it comes first.
  return dedupe([
    ...interleaveByPublisher(dedupe(localArticles)),
    ...interleaveByPublisher(dedupe(restArticles)),
  ]);
}

export async function fetchTopicPool(
  topic: NewsTopic,
  country?: string,
  language: string = "en"
): Promise<ArticleDTO[]> {
  // Language is part of the key: the same topic in two languages is two different pools,
  // and leaving it out would serve whichever one happened to be cached first.
  const key = `${topic}|${country ?? "-"}|${language}`;
  const cached = cacheGet(poolCache, key);
  if (cached) return cached;

  const pool = rememberPool(key, await assembleLocalFirst(sourcesFor(topic, country, language), country));
  cacheSet(poolCache, key, pool, POOL_TTL_MS);
  return pool;
}

/** The reader's own country across every topic, for the Local chip. */
export async function fetchLocalPool(country: string, language: string = "en"): Promise<ArticleDTO[]> {
  const key = `local|${country}|${language}`;
  const cached = cacheGet(poolCache, key);
  if (cached) return cached;

  const sources = localSourcesFor(country, language);
  if (sources.length === 0) return [];

  const pool = rememberPool(key, interleaveByPublisher(dedupe(await fetchAll(sources))));
  cacheSet(poolCache, key, pool, POOL_TTL_MS);
  return pool;
}

/**
 * Everything from every source. This is the floor under the feed: when a topic's own
 * pool runs out, paging continues here rather than dead-ending on "all caught up".
 */
export async function fetchGlobalPool(country?: string, language: string = "en"): Promise<ArticleDTO[]> {
  const key = `global|${country ?? "-"}|${language}`;
  const cached = cacheGet(poolCache, key);
  if (cached) return cached;

  const pool = rememberPool(
    key,
    await assembleLocalFirst(
      sourcesFor("top", country, language).concat(
        sourcesFor("world", country, language),
        sourcesFor("business", country, language),
        sourcesFor("technology", country, language),
        sourcesFor("crypto", country, language),
        sourcesFor("science", country, language)
      ),
      country
    )
  );

  cacheSet(poolCache, key, pool, POOL_TTL_MS);
  return pool;
}
