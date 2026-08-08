import { HackathonDTO } from "../../types";
import { logger } from "../../utils/logger";
import { fetchDevpostHackathons } from "./devpostProvider";
import { fetchUnstopHackathons } from "./unstopProvider";
import { fetchDevfolioHackathons } from "./devfolioProvider";

/**
 * Every hackathon index the app reads, merged into one list.
 *
 * Each source is fetched independently and a failure in one is dropped rather than failing
 * the request — the same rule the news feed follows for publishers. One dead index costs
 * breadth, never availability.
 */

const POOL_TTL_MS = 30 * 60 * 1000;

interface CacheEntry {
  value: HackathonDTO[];
  expiresAt: number;
}

let cache: CacheEntry | undefined;
/** Last good answer, kept without expiry so an upstream outage is a stale list, not none. */
let lastGood: HackathonDTO[] = [];
let inFlight: Promise<HackathonDTO[]> | undefined;

/**
 * The same event is often listed on more than one index. Matching on a normalised title
 * catches that; ids never would, since each index mints its own.
 */
function dedupe(hackathons: HackathonDTO[]): HackathonDTO[] {
  const seenIds = new Set<string>();
  const seenTitles = new Set<string>();
  const out: HackathonDTO[] = [];

  for (const hackathon of hackathons) {
    const titleKey = hackathon.title
      .toLowerCase()
      .replace(/[^a-z0-9 ]/g, "")
      .replace(/\s+/g, " ")
      .trim();

    if (seenIds.has(hackathon.id)) continue;
    if (titleKey.length > 6 && seenTitles.has(titleKey)) continue;

    seenIds.add(hackathon.id);
    if (titleKey.length > 6) seenTitles.add(titleKey);
    out.push(hackathon);
  }

  return out;
}

/**
 * Interleaves the sources rather than concatenating them.
 *
 * Unstop alone returns an order of magnitude more than the others, so a plain sort by
 * popularity would bury Devpost and Devfolio entirely and the deck would read as a single
 * site's feed. Round-robin keeps all three present from the first card.
 */
function interleaveBySource(hackathons: HackathonDTO[]): HackathonDTO[] {
  const queues = new Map<string, HackathonDTO[]>();
  for (const hackathon of hackathons) {
    const queue = queues.get(hackathon.source);
    if (queue) queue.push(hackathon);
    else queues.set(hackathon.source, [hackathon]);
  }

  // Busiest first inside each source, as a rough proxy for prominence.
  for (const queue of queues.values()) {
    queue.sort((a, b) => b.participants - a.participants);
  }

  const lists = [...queues.values()];
  const out: HackathonDTO[] = [];
  let placed = 0;

  for (let round = 0; placed < hackathons.length; round += 1) {
    for (const list of lists) {
      if (round < list.length) {
        out.push(list[round]);
        placed += 1;
      }
    }
  }

  return out;
}

async function assemble(): Promise<HackathonDTO[]> {
  const results = await Promise.allSettled([
    fetchDevpostHackathons().then((r) => r.hackathons),
    fetchUnstopHackathons(),
    fetchDevfolioHackathons(),
  ]);

  const collected: HackathonDTO[] = [];
  for (const result of results) {
    if (result.status === "fulfilled") collected.push(...result.value);
    else logger.warn("A hackathon index failed", result.reason);
  }

  const deduped = dedupe(collected);
  // Live events lead: those are the only ones a reader can still enter today.
  const open = deduped.filter((h) => h.state === "open");
  const upcoming = deduped.filter((h) => h.state !== "open");

  return [...interleaveBySource(open), ...interleaveBySource(upcoming)];
}

export async function fetchHackathons(): Promise<{ hackathons: HackathonDTO[]; degraded: boolean }> {
  if (cache && cache.expiresAt > Date.now()) {
    return { hackathons: cache.value, degraded: false };
  }

  if (!inFlight) {
    inFlight = assemble().finally(() => {
      inFlight = undefined;
    });
  }

  const hackathons = await inFlight;

  if (hackathons.length > 0) {
    cache = { value: hackathons, expiresAt: Date.now() + POOL_TTL_MS };
    lastGood = hackathons;
    // Fewer than two indexes answering is worth telling the client about.
    const sources = new Set(hackathons.map((h) => h.source)).size;
    return { hackathons, degraded: sources < 2 };
  }

  return { hackathons: lastGood, degraded: true };
}

/**
 * One listing by id, for features that need to record which hackathon something is about.
 *
 * Exists so the server never trusts a client-supplied listing. Availability rows carry a
 * snapshot of the hackathon so "who's ready for this one" still renders after the listing
 * drops out of the 30-minute pool — and taking that snapshot from here rather than from the
 * request body means a hostile client cannot invent a hackathon and mint a roster for it.
 *
 * Reads the pool without refreshing it: this is called on write paths that should not pay
 * for a three-index fan-out, and `lastGood` is kept without expiry precisely so an upstream
 * outage degrades to a stale answer rather than none.
 */
export function findHackathonById(externalId: string): HackathonDTO | undefined {
  const pool = cache?.value ?? lastGood;
  return pool.find((hackathon) => hackathon.id === externalId);
}
