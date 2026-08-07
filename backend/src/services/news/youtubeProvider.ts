import axios from "axios";
import { createHash } from "crypto";
import { VideoDTO } from "../../types";
import { logger } from "../../utils/logger";
import { parseFeed, RawFeedItem } from "./rssParser";
import { VIDEO_SOURCES, VideoSource, videoSourcesFor } from "./videoCatalog";

/**
 * Vertical news video, sourced from broadcasters' own YouTube channels.
 *
 * Two things this deliberately does *not* do:
 *
 * 1. It does not use the YouTube Data API. That would need a key, and its default quota
 *    (10k units/day) is spent by a few hundred readers — the same trap the article feed
 *    hit with NewsAPI. Every channel exposes an unauthenticated Atom uploads feed, which
 *    is unmetered, so the rail can page indefinitely without anyone provisioning anything.
 *
 * 2. It does not download or re-host any video. The client plays each clip through
 *    YouTube's own embedded player, which is what the platform's terms require and what
 *    keeps the publisher's playback counted.
 *
 * The uploads feed has no "is this a Short?" field, so shorts are separated here: a
 * hashtag in the title is taken at face value, and anything else is settled by asking
 * YouTube whether the /shorts/ URL answers directly or bounces to /watch. That verdict
 * never changes for a given video, so it is cached for the life of the process.
 */

/** Channel uploads are re-read no more often than this. */
const CHANNEL_TTL_MS = 15 * 60 * 1000;
/** A channel that failed is not retried immediately — usually it is gone, not flaky. */
const CHANNEL_FAILURE_TTL_MS = 5 * 60 * 1000;
/** The assembled, ordered rail for a country. */
const POOL_TTL_MS = 10 * 60 * 1000;
/** A handle that would not resolve is not re-fetched on every request. */
const HANDLE_FAILURE_TTL_MS = 30 * 60 * 1000;

const REQUEST_TIMEOUT_MS = 6000;
const PROBE_TIMEOUT_MS = 4000;

/** Channels fetched per wave, so one slow broadcaster cannot hold up the rail. */
const CHANNEL_CONCURRENCY = 6;
/** Shorts probes in flight at once. Kept modest: these are requests to a third party. */
const PROBE_CONCURRENCY = 8;

/**
 * How far back into a channel's uploads to look. Broadcasters post Shorts several times a
 * day, so ten recent uploads is enough to find them; scanning the whole feed would mostly
 * buy probes of month-old horizontal packages nobody will reach.
 */
const MAX_UPLOADS_SCANNED = 10;

/**
 * Channels contributing to one rail. The catalogue is ordered regional-first, so this cuts
 * the tail rather than the reader's own broadcasters — and twenty channels already yields
 * far more video than anyone pages through in a sitting.
 */
const POOL_SOURCE_LIMIT = 20;

/** Some YouTube endpoints answer differently to a non-browser agent. */
const USER_AGENT =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36";

/**
 * Declines the EU cookie interstitial up front.
 *
 * Without this, every request from a server hosted in the EU is answered with a 302 to
 * consent.youtube.com rather than the page itself — which silently broke the Shorts test
 * below, because *every* video then looked like a redirect. It cost nothing from a
 * developer machine outside the EU and emptied the rail entirely once deployed to
 * eu-north-1. These are the cookies the consent page itself sets when you decline.
 */
const CONSENT_COOKIE = "SOCS=CAI; CONSENT=YES+cb.20240101-00-p0.en+FX+111";

const YOUTUBE_HEADERS = { "User-Agent": USER_AGENT, Cookie: CONSENT_COOKIE };

/** Warned about once per process; a repeat every probe would bury the log. */
let didWarnAboutConsentWall = false;

interface CacheEntry<T> {
  value: T;
  expiresAt: number;
}

const channelCache = new Map<string, CacheEntry<VideoDTO[]>>();
const poolCache = new Map<string, CacheEntry<VideoDTO[]>>();
const handleCache = new Map<string, CacheEntry<string | null>>();
const inFlightChannels = new Map<string, Promise<VideoDTO[]>>();

/**
 * Whether a video id is a Short. A permanent property of the video, so this is never
 * expired — only trimmed if it somehow grows large enough to matter.
 */
const shortsVerdicts = new Map<string, boolean>();
const MAX_SHORTS_VERDICTS = 20_000;

/**
 * Last rail that had anything in it, kept without expiry. If the server loses network
 * access every channel resolves empty, and yesterday's clips beat an empty screen.
 */
const lastGoodPool = new Map<string, VideoDTO[]>();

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

function rememberVerdict(videoId: string, isShort: boolean): void {
  if (shortsVerdicts.size >= MAX_SHORTS_VERDICTS) {
    // Oldest-first: Map preserves insertion order, so dropping the head sheds the
    // verdicts least likely to be asked for again.
    const oldest = shortsVerdicts.keys().next();
    if (!oldest.done) shortsVerdicts.delete(oldest.value);
  }
  shortsVerdicts.set(videoId, isShort);
}

/** Runs `worker` over `items` with a fixed number in flight. */
async function mapWithConcurrency<T, R>(
  items: T[],
  limit: number,
  worker: (item: T) => Promise<R>
): Promise<R[]> {
  const results: R[] = new Array(items.length);
  let next = 0;

  const runners = Array.from({ length: Math.min(limit, items.length) }, async () => {
    for (;;) {
      const index = next;
      next += 1;
      if (index >= items.length) return;
      results[index] = await worker(items[index]);
    }
  });

  await Promise.all(runners);
  return results;
}

/**
 * The numeric channel id behind a public @handle.
 *
 * The uploads feed is only addressable by id, and handles are what publishers advertise,
 * so this bridges the two. The channel page carries its own id in several places; the
 * canonical link is the most stable of them.
 */
async function resolveChannelId(source: VideoSource): Promise<string | null> {
  if (source.channelId) return source.channelId;

  const cached = handleCache.get(source.handle);
  if (cached && (cached.value !== null || cached.expiresAt > Date.now())) return cached.value;

  try {
    const response = await axios.get<string>(`https://www.youtube.com/@${source.handle}`, {
      timeout: REQUEST_TIMEOUT_MS,
      responseType: "text",
      headers: { ...YOUTUBE_HEADERS, "Accept-Language": "en-US,en;q=0.9" },
      maxRedirects: 3,
      transformResponse: [(data) => data],
    });

    const html = response.data ?? "";
    const canonical = html.match(/https:\/\/www\.youtube\.com\/channel\/(UC[A-Za-z0-9_-]{22})/);
    const embedded = html.match(/"(?:channelId|externalId)"\s*:\s*"(UC[A-Za-z0-9_-]{22})"/);
    const channelId = canonical?.[1] ?? embedded?.[1] ?? null;

    if (!channelId) {
      logger.warn(`Could not resolve YouTube handle @${source.handle}`);
      cacheSet(handleCache, source.handle, null, HANDLE_FAILURE_TTL_MS);
      return null;
    }

    // A resolved id is permanent for practical purposes, so it never expires.
    handleCache.set(source.handle, { value: channelId, expiresAt: Number.MAX_SAFE_INTEGER });
    return channelId;
  } catch (err) {
    logger.warn(`YouTube handle unavailable: @${source.handle}`, err instanceof Error ? err.message : err);
    cacheSet(handleCache, source.handle, null, HANDLE_FAILURE_TTL_MS);
    return null;
  }
}

/**
 * A broadcaster's own channel picture, used as its logo.
 *
 * Taken from the channel page rather than bundled into the app: these are trademarked
 * marks we have no licence to redistribute, and serving Google's own CDN URL for the very
 * channel the video comes from keeps us a referrer rather than a republisher. It also
 * means a newsroom that rebrands is correct the next time the cache turns over.
 */
const channelLogos = new Map<string, CacheEntry<string | null>>();
const LOGO_TTL_MS = 24 * 60 * 60 * 1000;
const LOGO_FAILURE_TTL_MS = 60 * 60 * 1000;

export async function fetchChannelLogo(channelId: string): Promise<string | null> {
  const cached = cacheGet(channelLogos, channelId);
  if (cached !== undefined) return cached;

  try {
    const response = await axios.get<string>(`https://www.youtube.com/channel/${channelId}`, {
      timeout: REQUEST_TIMEOUT_MS,
      responseType: "text",
      headers: { ...YOUTUBE_HEADERS, "Accept-Language": "en-US,en;q=0.9" },
      maxRedirects: 3,
      transformResponse: [(data) => data],
    });

    const match = response.data?.match(/"avatar":\{"thumbnails":\[\{"url":"([^"]+)"/);
    const url = match?.[1]?.replace(/\\u0026/g, "&") ?? null;

    cacheSet(channelLogos, channelId, url, url ? LOGO_TTL_MS : LOGO_FAILURE_TTL_MS);
    return url;
  } catch (err) {
    logger.warn(`Could not read channel logo for ${channelId}`, err instanceof Error ? err.message : err);
    cacheSet(channelLogos, channelId, null, LOGO_FAILURE_TTL_MS);
    return null;
  }
}

function videoIdFrom(link: string): string | null {
  const watch = link.match(/[?&]v=([A-Za-z0-9_-]{11})/);
  if (watch) return watch[1];
  const short = link.match(/\/shorts\/([A-Za-z0-9_-]{11})/);
  return short ? short[1] : null;
}

/** Publishers tag their vertical uploads, which settles most of them without a request. */
function looksTaggedShort(title: string, description: string | null): boolean {
  const haystack = `${title} ${description ?? ""}`.toLowerCase();
  return /#shorts?\b/.test(haystack);
}

/**
 * Asks YouTube whether a video is a Short.
 *
 * `/shorts/<id>` serves a Short directly and redirects anything else to `/watch`, so the
 * status code alone is the answer — no key, no page parse, and a HEAD means no body is
 * transferred.
 *
 * Crucially, only a redirect *to /watch* counts as "not a Short". Anything else — a
 * consent wall, a captcha, a network failure — is undetermined rather than negative, and
 * is neither cached nor counted against the video. Reading every unexpected redirect as
 * "not a Short" is what made the whole rail collapse to two clips when this first went to
 * a server in the EU, and it did so silently.
 */
async function isShort(videoId: string): Promise<boolean | undefined> {
  const known = shortsVerdicts.get(videoId);
  if (known !== undefined) return known;

  try {
    const response = await axios.head(`https://www.youtube.com/shorts/${videoId}`, {
      timeout: PROBE_TIMEOUT_MS,
      maxRedirects: 0,
      validateStatus: () => true,
      headers: YOUTUBE_HEADERS,
    });

    if (response.status >= 200 && response.status < 300) {
      rememberVerdict(videoId, true);
      return true;
    }

    const location = String(response.headers?.location ?? "");
    if (/^https?:\/\/(www\.)?youtube\.com\/watch\b/.test(location)) {
      rememberVerdict(videoId, false);
      return false;
    }

    if (!didWarnAboutConsentWall) {
      didWarnAboutConsentWall = true;
      logger.warn(
        `YouTube is not answering Shorts probes directly (status ${response.status} -> ${location || "no location"}). ` +
          "Falling back to hashtags only, which will thin the video rail."
      );
    }
    return undefined;
  } catch {
    // Transient. Deliberately unrecorded so a dropped connection cannot permanently
    // mark a real Short as long-form.
    return undefined;
  }
}

function toVideo(
  source: VideoSource,
  videoId: string,
  title: string,
  description: string | null,
  thumbnailUrl: string | null,
  publishedAt: string | null,
  channelId: string
): VideoDTO {
  return {
    // Hashed like article ids so the two share one identity space — a saved video and a
    // saved article are the same kind of row to everything downstream.
    id: createHash("sha256").update(`https://www.youtube.com/shorts/${videoId}`).digest("hex"),
    videoId,
    title,
    description,
    url: `https://www.youtube.com/shorts/${videoId}`,
    // The uploads feed always advertises a thumbnail, but it is only ever a poster for the
    // player's loading state, so the canonical hqdefault URL is a fine stand-in when a
    // channel omits it.
    thumbnailUrl: thumbnailUrl ?? `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`,
    publisher: source.publisher,
    channelUrl: `https://www.youtube.com/channel/${channelId}`,
    country: source.countries?.[0] ?? null,
    region: source.region,
    publishedAt: publishedAt ?? new Date().toISOString(),
  };
}

async function fetchChannelShorts(source: VideoSource): Promise<VideoDTO[]> {
  const cached = cacheGet(channelCache, source.handle);
  if (cached) return cached;

  const pending = inFlightChannels.get(source.handle);
  if (pending) return pending;

  const request = (async (): Promise<VideoDTO[]> => {
    try {
      const channelId = await resolveChannelId(source);
      if (!channelId) {
        cacheSet(channelCache, source.handle, [], CHANNEL_FAILURE_TTL_MS);
        return [];
      }

      const response = await axios.get<string>(
        `https://www.youtube.com/feeds/videos.xml?channel_id=${channelId}`,
        {
          timeout: REQUEST_TIMEOUT_MS,
          responseType: "text",
          headers: { ...YOUTUBE_HEADERS, Accept: "application/atom+xml, application/xml, text/xml, */*" },
          maxRedirects: 3,
          transformResponse: [(data) => data],
        }
      );

      const candidates: { item: RawFeedItem; videoId: string }[] = [];
      for (const item of parseFeed(response.data)) {
        if (candidates.length >= MAX_UPLOADS_SCANNED) break;
        const videoId = videoIdFrom(item.link);
        if (videoId) candidates.push({ item, videoId });
      }

      // An undetermined probe falls back to the hashtag, which needs no network at all.
      const verdicts = await mapWithConcurrency(candidates, PROBE_CONCURRENCY, async ({ item, videoId }) => {
        if (looksTaggedShort(item.title, item.description)) return true;
        return (await isShort(videoId)) ?? false;
      });

      const videos = candidates
        .filter((_, index) => verdicts[index])
        .map(({ item, videoId }) =>
          toVideo(source, videoId, item.title, item.description, item.imageUrl, item.publishedAt, channelId)
        );

      cacheSet(channelCache, source.handle, videos, CHANNEL_TTL_MS);
      return videos;
    } catch (err) {
      // One dead channel must never take the rail down.
      logger.warn(`YouTube channel unavailable: @${source.handle}`, err instanceof Error ? err.message : err);
      cacheSet(channelCache, source.handle, [], CHANNEL_FAILURE_TTL_MS);
      return [];
    } finally {
      inFlightChannels.delete(source.handle);
    }
  })();

  inFlightChannels.set(source.handle, request);
  return request;
}

function dedupe(videos: VideoDTO[]): VideoDTO[] {
  const seen = new Set<string>();
  const out: VideoDTO[] = [];
  for (const video of videos) {
    if (seen.has(video.videoId)) continue;
    seen.add(video.videoId);
    out.push(video);
  }
  return out;
}

/**
 * Newest first, but round-robined across broadcasters inside each day so the rail does not
 * open with six clips from whichever newsroom posts most often.
 */
function interleaveByPublisher(videos: VideoDTO[]): VideoDTO[] {
  const byDay = new Map<number, VideoDTO[]>();

  for (const video of videos) {
    const day = Math.floor(new Date(video.publishedAt).getTime() / (24 * 60 * 60 * 1000));
    const bucket = byDay.get(day);
    if (bucket) bucket.push(video);
    else byDay.set(day, [video]);
  }

  const out: VideoDTO[] = [];

  for (const day of [...byDay.keys()].sort((a, b) => b - a)) {
    const bucket = byDay.get(day) ?? [];
    const queues = new Map<string, VideoDTO[]>();
    for (const video of bucket) {
      const queue = queues.get(video.publisher);
      if (queue) queue.push(video);
      else queues.set(video.publisher, [video]);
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

async function fetchAll(sources: VideoSource[]): Promise<VideoDTO[]> {
  const collected: VideoDTO[] = [];
  for (let i = 0; i < sources.length; i += CHANNEL_CONCURRENCY) {
    const wave = sources.slice(i, i + CHANNEL_CONCURRENCY);
    const results = await Promise.all(wave.map(fetchChannelShorts));
    for (const videos of results) collected.push(...videos);
  }
  return collected;
}

export interface NewsroomDTO {
  id: string;
  publisher: string;
  /** Short typographic mark, shown until the logo loads and if it cannot be reached. */
  mark: string;
  region: string;
  country: string | null;
  logoUrl: string | null;
}

/**
 * The broadcaster list with logos, for the onboarding hero.
 *
 * Read by every new reader on first launch, and the answer changes about as often as a
 * newsroom rebrands — so the underlying logo lookups are cached for a day.
 */
export async function fetchNewsrooms(): Promise<NewsroomDTO[]> {
  const sources = VIDEO_SOURCES.filter((source) => source.channelId !== undefined);

  const logos = await mapWithConcurrency(sources, CHANNEL_CONCURRENCY, (source) =>
    fetchChannelLogo(source.channelId as string)
  );

  return sources.map((source, index) => ({
    id: source.handle,
    publisher: source.publisher,
    mark: markFor(source.publisher),
    region: source.region,
    country: source.countries?.[0] ?? null,
    logoUrl: logos[index],
  }));
}

/**
 * The mark the client draws before a logo arrives, and permanently for any channel whose
 * picture cannot be read.
 *
 * Most of these newsrooms *are* an acronym — BBC, NDTV, CNA — and the acronym is the
 * recognisable part, so it is preferred whole over anything derived from the full name.
 * Initialising the words instead turned "BBC News" into "B".
 */
function markFor(publisher: string): string {
  const cleaned = publisher.replace(/\([^)]*\)/g, "").trim();
  const words = cleaned.split(/\s+/).filter(Boolean);

  // An existing all-caps token is the brand; take the longest one.
  const acronyms = words
    .filter((word) => /^[A-Z0-9][A-Z0-9.-]{1,6}$/.test(word))
    .sort((a, b) => b.length - a.length);
  if (acronyms.length > 0) return acronyms[0].replace(/[.-]/g, "").slice(0, 7);

  const meaningful = words.filter((word) => !/^(news|tv|the|of|and)$/i.test(word));
  const chosen = meaningful.length > 0 ? meaningful : words;

  // One word left: show the word, not its first letter.
  if (chosen.length === 1) return chosen[0].slice(0, 7).toUpperCase();

  return chosen
    .map((word) => word[0])
    .join("")
    .slice(0, 4)
    .toUpperCase();
}

export interface VideoPool {
  videos: VideoDTO[];
  /** True when some broadcasters could not be reached, so a thin rail can be explained. */
  degraded: boolean;
}

/**
 * The rail for a reader: their own broadcasters first, then their region, then the wires.
 *
 * Ordering the regional group independently and concatenating is what actually keeps local
 * video at the front — interleaving the combined list by recency would scatter it among
 * the international channels, which is the bug the article feed already had to fix.
 */
export async function fetchVideoPool(country?: string, language: string = "en"): Promise<VideoPool> {
  // Language belongs in the key for the same reason it does in the article pools: the
  // same country in two languages is two different rails.
  const key = `${country ?? "-"}|${language}`;
  const cached = cacheGet(poolCache, key);
  if (cached) return { videos: cached, degraded: false };

  const sources = videoSourcesFor(country, language).slice(0, POOL_SOURCE_LIMIT);
  const local = country ? sources.filter((source) => source.countries?.includes(country)) : [];
  const rest = sources.filter((source) => !local.includes(source));

  const [localVideos, restVideos] = await Promise.all([fetchAll(local), fetchAll(rest)]);
  const videos = dedupe([
    ...interleaveByPublisher(dedupe(localVideos)),
    ...interleaveByPublisher(dedupe(restVideos)),
  ]);

  const answered = new Set(videos.map((video) => video.publisher)).size;
  const degraded = answered < Math.min(3, sources.length);

  if (videos.length > 0) {
    cacheSet(poolCache, key, videos, POOL_TTL_MS);
    lastGoodPool.set(key, videos);
    return { videos, degraded };
  }

  const fallback = lastGoodPool.get(key) ?? [];
  return { videos: fallback, degraded: true };
}

/**
 * Pulls the busiest rails in the background at boot so the first reader to open the video
 * tab does not pay for resolving forty handles. Nothing waits on this.
 */
export function warmVideoCache(countries: string[] = []): void {
  void (async () => {
    for (const country of [undefined, ...countries]) {
      try {
        const pool = await fetchVideoPool(country);
        logger.info(`Warmed ${country ?? "global"} video rail: ${pool.videos.length} shorts`);
      } catch (err) {
        logger.warn(`Could not warm ${country ?? "global"} video rail`, err instanceof Error ? err.message : err);
      }
    }
  })();
}
