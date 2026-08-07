import axios from "axios";
import { HackathonDTO } from "../../types";
import { logger } from "../../utils/logger";

/**
 * Unstop listings.
 *
 * By far the largest of the three indexes — six thousand open opportunities against
 * Devpost's hundred — and the only one with real depth on Indian campus hackathons, which
 * matters for a reader base the feed already leans regional for.
 */

const ENDPOINT = "https://unstop.com/api/public/opportunity/search-result";
const REQUEST_TIMEOUT_MS = 10_000;
const PAGES = 3;
const PER_PAGE = 30;
const USER_AGENT = "Mozilla/5.0 (compatible; SwissSig/1.0; +https://swisssig.app)";

interface UnstopPrize {
  rank?: string | null;
  cash?: number | null;
  currency?: string | null;
}

interface UnstopItem {
  id: number;
  title: string;
  public_url: string;
  region?: string | null;
  regn_open?: number | null;
  end_date?: string | null;
  logoUrl2?: string | null;
  registerCount?: number | null;
  organisation?: { name?: string | null } | null;
  filters?: { name?: string | null; type?: string | null }[] | null;
}

/** Unstop reports currency as a Font Awesome icon name rather than a code. */
function symbolFor(currency: string | null | undefined): string {
  switch (currency) {
    case "fa-rupee":
      return "₹";
    case "fa-dollar":
    case "fa-usd":
      return "$";
    case "fa-euro":
      return "€";
    case "fa-gbp":
      return "£";
    default:
      return "";
  }
}

/**
 * Total pool rather than the top prize: several entries carry a null `cash` for
 * certificate-only ranks, and summing what is actually stated is the honest figure.
 */
function prizePool(prizes: UnstopPrize[] | null | undefined): string | null {
  if (!prizes || prizes.length === 0) return null;

  const total = prizes.reduce((sum, prize) => sum + (prize.cash ?? 0), 0);
  if (total <= 0) return null;

  const symbol = symbolFor(prizes.find((prize) => prize.currency)?.currency);
  return `${symbol}${total.toLocaleString("en-US")}`;
}

function formatDate(raw: string | null | undefined): string {
  if (!raw) return "";
  const date = new Date(raw);
  if (Number.isNaN(date.getTime())) return "";
  return date.toLocaleDateString("en-US", { month: "short", day: "2-digit", year: "numeric" });
}

function toHackathon(raw: UnstopItem & { prizes?: UnstopPrize[] | null }): HackathonDTO {
  const isOnline = (raw.region ?? "").toLowerCase() === "online";
  const deadline = formatDate(raw.end_date);

  return {
    id: `unstop-${raw.id}`,
    title: raw.title.trim(),
    url: `https://unstop.com/${raw.public_url}`,
    dates: deadline ? `Closes ${deadline}` : "",
    thumbnailUrl: raw.logoUrl2 ?? null,
    location: isOnline ? "Online" : "In person",
    isOnline,
    prize: prizePool(raw.prizes),
    participants: raw.registerCount ?? 0,
    // Unstop only lists opportunities that are open for registration, so anything with
    // the flag set is live and the rest are treated as not yet started.
    state: raw.regn_open === 1 ? "open" : "upcoming",
    organization: raw.organisation?.name?.trim() || null,
    themes: (raw.filters ?? [])
      .filter((filter) => filter.type === "category" || filter.type === "skill")
      .map((filter) => filter.name ?? "")
      .filter(Boolean)
      .slice(0, 4),
    timeLeft: null,
    source: "Unstop",
  };
}

async function fetchPage(page: number): Promise<UnstopItem[]> {
  try {
    const response = await axios.get(ENDPOINT, {
      timeout: REQUEST_TIMEOUT_MS,
      params: { opportunity: "hackathons", page, per_page: PER_PAGE },
      headers: { "User-Agent": USER_AGENT, Accept: "application/json" },
    });
    return response.data?.data?.data ?? [];
  } catch (err) {
    logger.warn(`Unstop page ${page} unavailable`, err instanceof Error ? err.message : err);
    return [];
  }
}

export async function fetchUnstopHackathons(): Promise<HackathonDTO[]> {
  const pages = await Promise.all(Array.from({ length: PAGES }, (_, i) => fetchPage(i + 1)));
  return pages.flat().map(toHackathon);
}
