import axios from "axios";
import { HackathonDTO } from "../../types";
import { logger } from "../../utils/logger";

/**
 * Hackathon listings, read from Devpost's public JSON index.
 *
 * The same shape as every other provider here: an unauthenticated public endpoint, cached
 * server-side, so no key has to be provisioned and no per-reader quota can be exhausted.
 * Devpost is the largest single index of these events and the only one that publishes a
 * machine-readable list without an application process.
 */

const DEVPOST_ENDPOINT = "https://devpost.com/api/hackathons";
const REQUEST_TIMEOUT_MS = 8000;
/** Listings change on the order of days, not minutes. */
const POOL_TTL_MS = 30 * 60 * 1000;
const USER_AGENT = "Mozilla/5.0 (compatible; SwissSig/1.0; +https://swisssig.app)";

/** Devpost paginates at nine per page; this is enough to fill a long scroll. */
const PAGES_PER_STATE = 4;

interface CacheEntry {
  value: HackathonDTO[];
  expiresAt: number;
}

let cache: CacheEntry | undefined;
/** Last good answer, kept without expiry so an upstream outage is not an empty screen. */
let lastGood: HackathonDTO[] = [];
let inFlight: Promise<HackathonDTO[]> | undefined;

interface DevpostHackathon {
  id: number;
  title: string;
  url: string;
  submission_period_dates: string;
  thumbnail_url: string | null;
  displayed_location?: { location?: string } | null;
  prize_amount?: string | null;
  registrations_count?: number | null;
  open_state?: string | null;
  organization_name?: string | null;
  themes?: { name: string }[] | null;
  time_left_to_submission?: string | null;
}

/**
 * Devpost returns prizes as an HTML fragment — `$<span data-currency-value>17,575</span>`
 * — so the markup is stripped rather than shown to the reader.
 */
function plainText(value: string | null | undefined): string | null {
  if (!value) return null;
  const text = value
    .replace(/<[^>]*>/g, "")
    .replace(/&amp;/g, "&")
    .replace(/&nbsp;/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  return text.length > 0 ? text : null;
}

/** Thumbnails come back protocol-relative, which no native client can load. */
function absoluteUrl(value: string | null | undefined): string | null {
  if (!value) return null;
  if (value.startsWith("//")) return `https:${value}`;
  if (value.startsWith("http")) return value;
  return null;
}

function toHackathon(raw: DevpostHackathon): HackathonDTO {
  const location = plainText(raw.displayed_location?.location) ?? "Online";

  return {
    id: String(raw.id),
    title: raw.title.trim(),
    url: raw.url,
    dates: plainText(raw.submission_period_dates) ?? "",
    thumbnailUrl: absoluteUrl(raw.thumbnail_url),
    location,
    isOnline: /online|virtual|anywhere/i.test(location),
    prize: plainText(raw.prize_amount),
    participants: raw.registrations_count ?? 0,
    // "open" means submissions are being accepted right now; "upcoming" means it has not
    // started. Anything else is treated as ended and filtered out before this.
    state: raw.open_state === "open" ? "open" : "upcoming",
    organization: plainText(raw.organization_name),
    themes: (raw.themes ?? []).map((theme) => theme.name).filter(Boolean).slice(0, 4),
    timeLeft: plainText(raw.time_left_to_submission),
    source: "Devpost",
  };
}

async function fetchPage(status: "open" | "upcoming", page: number): Promise<DevpostHackathon[]> {
  try {
    const response = await axios.get<{ hackathons?: DevpostHackathon[] }>(DEVPOST_ENDPOINT, {
      timeout: REQUEST_TIMEOUT_MS,
      params: { "status[]": status, page },
      headers: { "User-Agent": USER_AGENT, Accept: "application/json" },
    });
    return response.data?.hackathons ?? [];
  } catch (err) {
    // One bad page must not empty the list; the others still stand.
    logger.warn(`Devpost page ${status}/${page} unavailable`, err instanceof Error ? err.message : err);
    return [];
  }
}

async function assemble(): Promise<HackathonDTO[]> {
  const requests: Promise<DevpostHackathon[]>[] = [];
  for (const status of ["open", "upcoming"] as const) {
    for (let page = 1; page <= PAGES_PER_STATE; page += 1) {
      requests.push(fetchPage(status, page));
    }
  }

  const pages = await Promise.all(requests);

  const seen = new Set<string>();
  const hackathons: HackathonDTO[] = [];

  for (const raw of pages.flat()) {
    const hackathon = toHackathon(raw);
    if (seen.has(hackathon.id)) continue;
    seen.add(hackathon.id);
    hackathons.push(hackathon);
  }

  // Live events first — those are the ones a reader can still enter today — then the
  // upcoming ones, each group with the busiest at the top as a rough proxy for prominence.
  return hackathons.sort((a, b) => {
    if (a.state !== b.state) return a.state === "open" ? -1 : 1;
    return b.participants - a.participants;
  });
}

export async function fetchDevpostHackathons(): Promise<{ hackathons: HackathonDTO[]; degraded: boolean }> {
  if (cache && cache.expiresAt > Date.now()) {
    return { hackathons: cache.value, degraded: false };
  }

  // Collapses a burst of readers onto one upstream fetch.
  if (!inFlight) {
    inFlight = assemble().finally(() => {
      inFlight = undefined;
    });
  }

  const hackathons = await inFlight;

  if (hackathons.length > 0) {
    cache = { value: hackathons, expiresAt: Date.now() + POOL_TTL_MS };
    lastGood = hackathons;
    return { hackathons, degraded: false };
  }

  return { hackathons: lastGood, degraded: true };
}
