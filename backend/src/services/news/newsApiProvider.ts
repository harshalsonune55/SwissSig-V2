import axios from "axios";
import { env } from "../../config/env";
import { ArticleDTO } from "../../types";
import { logger } from "../../utils/logger";
import { NewsTopic, newsApiCategoryFor, newsApiQueryFor } from "./feedCatalog";
import { articleIdFor } from "./rssProvider";

interface NewsApiArticle {
  title: string;
  description: string | null;
  url: string;
  urlToImage: string | null;
  author: string | null;
  publishedAt: string;
  source: { name: string | null };
}

interface NewsApiResponse {
  status: string;
  totalResults: number;
  articles: NewsApiArticle[];
}

const CACHE_TTL_MS = 15 * 60 * 1000;
const FAILURE_TTL_MS = 2 * 60 * 1000;
const CACHE_MAX_ENTRIES = 500;
const REQUEST_TIMEOUT_MS = 8000;

/**
 * NewsAPI refuses any request whose `page * pageSize` reaches past this on the developer
 * plan, so paging naively past it returns nothing at all.
 */
const PROVIDER_RESULT_CAP = 100;

/**
 * The developer plan allows 100 requests per 24 hours. Once that is spent every further
 * call returns 429, so continuing to ask wastes time on requests that cannot succeed and
 * adds latency to a feed that RSS can serve immediately. The breaker latches until the
 * quota window plausibly rolls over.
 */
const QUOTA_COOLDOWN_MS = 30 * 60 * 1000;
let quotaExhaustedUntil = 0;

export function isRateLimited(): boolean {
  return Date.now() < quotaExhaustedUntil;
}

interface CacheEntry {
  articles: ArticleDTO[];
  expiresAt: number;
}

const responseCache = new Map<string, CacheEntry>();

function cacheGet(key: string): ArticleDTO[] | undefined {
  const entry = responseCache.get(key);
  if (!entry) return undefined;
  if (entry.expiresAt < Date.now()) {
    responseCache.delete(key);
    return undefined;
  }
  return entry.articles;
}

function cacheSet(key: string, articles: ArticleDTO[], ttl: number): void {
  if (responseCache.size >= CACHE_MAX_ENTRIES) {
    const oldest = responseCache.keys().next().value;
    if (oldest) responseCache.delete(oldest);
  }
  responseCache.set(key, { articles, expiresAt: Date.now() + ttl });
}

function usable(raw: NewsApiArticle): boolean {
  // The image requirement matches the RSS path: cards are image-led, so a story with no
  // photo would only ever render as a grey placeholder.
  return (
    Boolean(raw.url) &&
    Boolean(raw.title) &&
    raw.title !== "[Removed]" &&
    typeof raw.urlToImage === "string" &&
    raw.urlToImage.trim().length > 0
  );
}

function mapArticle(raw: NewsApiArticle): ArticleDTO {
  return {
    id: articleIdFor(raw.url),
    title: raw.title,
    description: raw.description,
    url: raw.url,
    urlToImage: raw.urlToImage,
    sourceName: raw.source?.name ?? null,
    author: raw.author,
    publishedAt: raw.publishedAt,
  };
}

/**
 * One NewsAPI call. Resolves to an empty list on any failure: this provider is now one
 * contributor to a blended feed rather than the whole feed, so its problems must not
 * become the reader's.
 */
async function query(path: string, params: Record<string, string | number | undefined>): Promise<ArticleDTO[]> {
  if (isRateLimited()) return [];

  const key = `${path}?${JSON.stringify(params)}`;
  const cached = cacheGet(key);
  if (cached) return cached;

  try {
    const response = await axios.get<NewsApiResponse>(`https://newsapi.org/v2/${path}`, {
      params: { ...params, apiKey: env.newsApiKey },
      timeout: REQUEST_TIMEOUT_MS,
    });
    const articles = response.data.articles.filter(usable).map(mapArticle);
    cacheSet(key, articles, CACHE_TTL_MS);
    return articles;
  } catch (err) {
    const status = axios.isAxiosError(err) ? err.response?.status : undefined;
    const code = axios.isAxiosError(err) ? (err.response?.data as { code?: string } | undefined)?.code : undefined;

    if (status === 429 || code === "rateLimited") {
      quotaExhaustedUntil = Date.now() + QUOTA_COOLDOWN_MS;
      logger.warn("NewsAPI quota exhausted; serving the feed from publisher RSS until it resets");
    } else if (status === 401 || code === "apiKeyInvalid" || code === "apiKeyMissing") {
      // A bad key never fixes itself, so stop asking until the process restarts.
      quotaExhaustedUntil = Date.now() + QUOTA_COOLDOWN_MS;
      logger.error("NewsAPI rejected the API key; check NEWS_API_KEY");
    } else {
      logger.warn("NewsAPI request failed", err instanceof Error ? err.message : err);
    }

    cacheSet(key, [], FAILURE_TTL_MS);
    return [];
  }
}

/**
 * Search terms used to reach past the shallow `top-headlines` pool into the far larger
 * `everything` index, so successive pages keep surfacing unseen material.
 */
const DEEP_QUERY_TERMS: Record<NewsTopic, string[]> = {
  top: ["breaking news", "world", "politics", "international"],
  world: ["world", "politics", "international", "climate", "conflict", "diplomacy"],
  business: ["markets", "economy", "inflation", "stocks", "earnings", "trade", "banking", "investment"],
  technology: ["technology", "artificial intelligence", "startups", "software", "semiconductors", "cybersecurity"],
  crypto: ["bitcoin", "ethereum", "crypto regulation", "stablecoin", "blockchain", "digital assets"],
  science: ["science", "space", "climate research", "medicine", "physics"],
};

export interface NewsApiPageParams {
  topic: NewsTopic;
  /** Zero-based index of the request within this topic, used to pick a query window. */
  slot: number;
  pageSize: number;
  country?: string;
  language: string;
}

/**
 * A slice of NewsAPI material for a topic. `slot` walks a map of (query, page) pairs that
 * all stay inside the provider's result cap; running off the end of that map returns
 * empty, which the caller treats as "this provider has no more to give" rather than as
 * the end of the feed.
 */
export async function fetchNewsApiSlot({
  topic,
  slot,
  pageSize,
  country,
  language,
}: NewsApiPageParams): Promise<ArticleDTO[]> {
  if (isRateLimited()) return [];

  const boundedPageSize = Math.min(PROVIDER_RESULT_CAP, Math.max(1, pageSize));
  const pagesPerQuery = Math.max(1, Math.floor(PROVIDER_RESULT_CAP / boundedPageSize));
  const category = newsApiCategoryFor(topic);

  // The first slots read headlines, which are the freshest but shallowest pool.
  if (slot < pagesPerQuery) {
    // `country` and `language` are mutually exclusive on top-headlines, and a country
    // code already implies its local edition.
    const params = country
      ? { country, category, page: slot + 1, pageSize: boundedPageSize }
      : { language, category, page: slot + 1, pageSize: boundedPageSize };

    const headlines = await query("top-headlines", params);
    if (headlines.length > 0) return headlines;
  }

  const terms = DEEP_QUERY_TERMS[topic];
  const deepSlot = Math.max(0, slot - pagesPerQuery);
  const termIndex = Math.floor(deepSlot / pagesPerQuery);
  if (termIndex >= terms.length) return [];

  const explicitQuery = newsApiQueryFor(topic);

  return query("everything", {
    q: explicitQuery ?? terms[termIndex],
    language,
    sortBy: "publishedAt",
    page: (deepSlot % pagesPerQuery) + 1,
    pageSize: boundedPageSize,
  });
}

/** How many slots a topic can serve before NewsAPI is exhausted for it. */
export function newsApiSlotCount(topic: NewsTopic, pageSize: number): number {
  const boundedPageSize = Math.min(PROVIDER_RESULT_CAP, Math.max(1, pageSize));
  const pagesPerQuery = Math.max(1, Math.floor(PROVIDER_RESULT_CAP / boundedPageSize));
  return pagesPerQuery + DEEP_QUERY_TERMS[topic].length * pagesPerQuery;
}
