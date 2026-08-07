import axios from "axios";
import { HackathonDTO } from "../../types";
import { logger } from "../../utils/logger";

/**
 * Devfolio listings.
 *
 * The smallest of the three by count, but the only one publishing a proper wide cover
 * image per event rather than a square logo — which is what the card banner actually wants.
 */

const ENDPOINT = "https://api.devfolio.co/api/search/hackathons";
const REQUEST_TIMEOUT_MS = 10_000;
const PAGE_SIZE = 50;
const USER_AGENT = "Mozilla/5.0 (compatible; SwissSig/1.0; +https://swisssig.app)";

interface DevfolioSource {
  uuid: string;
  name: string;
  slug: string;
  starts_at?: string | null;
  ends_at?: string | null;
  is_online?: boolean | null;
  city?: string | null;
  country?: string | null;
  cover_img?: string | null;
  tagline?: string | null;
  participants_count?: number | null;
  hackathon_setting?: { reg_starts_at?: string | null } | null;
  themes?: { name?: string | null }[] | null;
}

function formatRange(start: string | null | undefined, end: string | null | undefined): string {
  const from = start ? new Date(start) : null;
  const to = end ? new Date(end) : null;
  const opts: Intl.DateTimeFormatOptions = { month: "short", day: "2-digit" };

  if (from && to && !Number.isNaN(from.getTime()) && !Number.isNaN(to.getTime())) {
    return `${from.toLocaleDateString("en-US", opts)} - ${to.toLocaleDateString("en-US", { ...opts, year: "numeric" })}`;
  }
  if (from && !Number.isNaN(from.getTime())) {
    return from.toLocaleDateString("en-US", { ...opts, year: "numeric" });
  }
  return "";
}

function toHackathon(source: DevfolioSource, applicationsOpen: boolean): HackathonDTO {
  const isOnline = source.is_online !== false;
  const place = [source.city, source.country].filter(Boolean).join(", ");

  return {
    id: `devfolio-${source.uuid}`,
    title: source.name.trim(),
    url: `https://${source.slug}.devfolio.co`,
    dates: formatRange(source.starts_at, source.ends_at),
    thumbnailUrl: source.cover_img ?? null,
    location: isOnline ? "Online" : place || "In person",
    isOnline,
    // Devfolio publishes prize *names* but no amounts, so there is nothing honest to show.
    prize: null,
    participants: source.participants_count ?? 0,
    state: applicationsOpen ? "open" : "upcoming",
    organization: null,
    themes: (source.themes ?? []).map((theme) => theme.name ?? "").filter(Boolean).slice(0, 4),
    timeLeft: source.tagline?.trim() || null,
    source: "Devfolio",
  };
}

async function fetchByStatus(type: "application_open" | "upcoming"): Promise<HackathonDTO[]> {
  try {
    const response = await axios.post(
      ENDPOINT,
      { type, from: 0, size: PAGE_SIZE },
      {
        timeout: REQUEST_TIMEOUT_MS,
        headers: { "User-Agent": USER_AGENT, "Content-Type": "application/json", Accept: "application/json" },
      }
    );

    const hits = response.data?.hits?.hits ?? [];
    return hits
      .map((hit: { _source?: DevfolioSource }) => hit._source)
      .filter((source: DevfolioSource | undefined): source is DevfolioSource => Boolean(source?.uuid))
      .map((source: DevfolioSource) => toHackathon(source, type === "application_open"));
  } catch (err) {
    logger.warn(`Devfolio ${type} unavailable`, err instanceof Error ? err.message : err);
    return [];
  }
}

export async function fetchDevfolioHackathons(): Promise<HackathonDTO[]> {
  const [open, upcoming] = await Promise.all([fetchByStatus("application_open"), fetchByStatus("upcoming")]);
  return [...open, ...upcoming];
}
