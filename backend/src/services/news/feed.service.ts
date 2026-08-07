import { ArticleDTO, ApiError } from "../../types";
import { NewsTopic, isNewsTopic } from "./feedCatalog";
import { fetchNewsApiSlot, isRateLimited, newsApiSlotCount } from "./newsApiProvider";
import { fetchGlobalPool, fetchLocalPool, fetchTopicPool } from "./rssProvider";

/** "local" is a country scope rather than a subject, so it sits outside NewsTopic. */
export type FeedTopic = NewsTopic | "local";

export function parseTopic(raw: unknown): FeedTopic {
  if (typeof raw !== "string") return "top";
  const value = raw.trim().toLowerCase();
  if (value === "local") return "local";
  if (isNewsTopic(value)) return value;

  // Tolerate the categories the previous client sent so an app that has not updated
  // yet keeps working instead of silently falling back to an unrelated feed.
  const legacy: Record<string, FeedTopic> = {
    all: "top",
    general: "top",
    markets: "business",
    economy: "business",
    money: "business",
    international: "world",
    tech: "technology",
  };
  return legacy[value] ?? "top";
}

export interface FeedParams {
  page: number;
  pageSize: number;
  topic: FeedTopic;
  /** ISO-3166-1 alpha-2, used to lead the feed with local coverage. */
  country?: string;
  /** ISO 639-1 code the reader picked during onboarding. */
  language: string;
}

export interface FeedResult {
  articles: ArticleDTO[];
  totalResults: number;
  hasMore: boolean;
  /** Lets the client explain a thin feed instead of showing "all caught up". */
  degraded: boolean;
}

interface CacheEntry {
  sequence: ArticleDTO[];
  expiresAt: number;
}

/**
 * The full ordered run of articles for a (topic, country) pair. Assembled once and
 * paged by slicing, because RSS has no page parameter — a feed hands over its entire
 * current window in one response.
 */
const sequenceCache = new Map<string, CacheEntry>();
const SEQUENCE_TTL_MS = 5 * 60 * 1000;

function concatUnique(...lists: ArticleDTO[][]): ArticleDTO[] {
  const seen = new Set<string>();
  const out: ArticleDTO[] = [];
  for (const list of lists) {
    for (const article of list) {
      if (seen.has(article.id)) continue;
      seen.add(article.id);
      out.push(article);
    }
  }
  return out;
}

/** Just the chosen topic's own sources — a handful of feeds, so this is quick. */
async function fetchPrimaryPool(topic: FeedTopic, country?: string, language: string = "en"): Promise<ArticleDTO[]> {
  if (topic === "local" && country) return fetchLocalPool(country, language);
  return fetchTopicPool(topic === "local" ? "top" : topic, country, language);
}

/**
 * The reader's chosen topic first, then everything else the catalogue has. The tail is what
 * stops the feed dead-ending: once the topic itself is read out, paging continues into
 * adjacent coverage rather than reporting the feed exhausted.
 *
 * Only called once paging actually reaches the tail. Building it eagerly meant the very
 * first page waited on every source in the catalogue — around 24 seconds on a cold cache,
 * which is indistinguishable from the feed not loading at all.
 */
async function buildSequence(topic: FeedTopic, country?: string, language: string = "en"): Promise<ArticleDTO[]> {
  const key = `${topic}|${country ?? "-"}|${language}`;
  const cached = sequenceCache.get(key);
  if (cached && cached.expiresAt > Date.now()) return cached.sequence;

  const primary = await fetchPrimaryPool(topic, country, language);
  const global = await fetchGlobalPool(country, language);
  const sequence = concatUnique(primary, global);

  if (sequence.length > 0) {
    sequenceCache.set(key, { sequence, expiresAt: Date.now() + SEQUENCE_TTL_MS });
  }
  return sequence;
}

export async function fetchFeed({ page, pageSize, topic, country, language }: FeedParams): Promise<FeedResult> {
  const offset = (page - 1) * pageSize;

  // Fast path: this page fits entirely inside the topic's own pool, so the wider
  // catalogue does not need fetching yet.
  const primary = await fetchPrimaryPool(topic, country, language);
  if (offset + pageSize <= primary.length) {
    return {
      articles: primary.slice(offset, offset + pageSize),
      totalResults: primary.length,
      hasMore: true,
      degraded: false,
    };
  }

  const sequence = await buildSequence(topic, country, language);

  if (offset < sequence.length) {
    const articles = sequence.slice(offset, offset + pageSize);
    return {
      articles,
      totalResults: sequence.length,
      // More of the sequence remains, or the NewsAPI tail begins after it.
      hasMore: offset + pageSize < sequence.length || !isRateLimited(),
      degraded: false,
    };
  }

  // The catalogue is read out. Continue into NewsAPI's deep index, which indexes far
  // more material than any publisher feed exposes.
  const newsApiTopic: NewsTopic = topic === "local" ? "top" : topic;
  const pagesOfSequence = Math.ceil(sequence.length / pageSize);
  const slot = page - pagesOfSequence - 1;

  if (slot >= 0 && slot < newsApiSlotCount(newsApiTopic, pageSize) && !isRateLimited()) {
    const articles = await fetchNewsApiSlot({ topic: newsApiTopic, slot, pageSize, country, language });
    if (articles.length > 0) {
      return {
        articles,
        totalResults: sequence.length + articles.length,
        hasMore: slot + 1 < newsApiSlotCount(newsApiTopic, pageSize),
        degraded: false,
      };
    }
  }

  if (sequence.length === 0) {
    // Nothing from any provider at all: the server cannot reach the outside world, or
    // every feed is down. The client must show a retry, not "you're all caught up".
    throw new ApiError(
      503,
      "NEWS_UNAVAILABLE",
      isRateLimited()
        ? "News is temporarily unavailable. The news provider quota is used up and publisher feeds could not be reached."
        : "News is temporarily unavailable. Please try again."
    );
  }

  return { articles: [], totalResults: sequence.length, hasMore: false, degraded: isRateLimited() };
}
