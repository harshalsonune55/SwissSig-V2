/**
 * The broadcasters SwissSig pulls vertical video (YouTube Shorts) from.
 *
 * Regional-first by design: the video rail is meant to feel like the reader's own
 * newsroom, so the catalogue is organised by country and the pool is assembled with the
 * reader's own broadcasters ahead of the international wires — the same rule the article
 * feed follows in `rssProvider`.
 *
 * Every entry carries both the public @handle and the channel id it resolved to when it
 * was added. The handle is what a publisher advertises and what makes a line checkable by
 * eye; the id is what the uploads feed is actually addressable by. Pinning the id means a
 * cold boot goes straight to thirty-odd small Atom feeds instead of first downloading
 * thirty-odd 2 MB channel pages to look the ids up.
 *
 * An entry with no `channelId` still works — the handle is resolved at runtime and cached
 * (see `youtubeProvider`) — and one that cannot be resolved at all degrades to no videos
 * rather than an error, so a stale line costs breadth, never availability.
 */

export interface VideoSource {
  /** Publisher name shown under the video. */
  publisher: string;
  /** Public YouTube handle, without the leading "@". */
  handle: string;
  /** Channel id this handle resolved to. Skips handle resolution entirely. */
  channelId?: string;
  /** ISO-3166-1 alpha-2 codes this broadcaster counts as regional coverage for. */
  countries?: string[];
  /** Coarse grouping shown as a badge and used to widen a thin regional pool. */
  region: VideoRegion;
  /** ISO 639-1 language this channel broadcasts in. Omitted means English. */
  language?: string;
}

export const DEFAULT_VIDEO_LANGUAGE = "en";

export function videoLanguageOf(source: VideoSource): string {
  return source.language ?? DEFAULT_VIDEO_LANGUAGE;
}

export type VideoRegion = "world" | "americas" | "europe" | "middle-east" | "asia" | "oceania" | "africa";

export const VIDEO_SOURCES: VideoSource[] = [
  // ---- International wires ------------------------------------------------------
  { publisher: "BBC News", handle: "BBCNews", channelId: "UC16niRr50-MSBwiO3YDb3RA", region: "world" },
  { publisher: "Al Jazeera English", handle: "aljazeeraenglish", channelId: "UCNye-wNBqNL5ZzHSJj3l8Bg", region: "world" },
  { publisher: "DW News", handle: "dwnews", channelId: "UCknLrEdhRCp1aegoMqRaCZg", region: "world", countries: ["de"] },
  { publisher: "FRANCE 24 English", handle: "France24_en", channelId: "UCQfwfsi5VrQ8yKZ-UWmAEFg", region: "world", countries: ["fr"] },
  { publisher: "Reuters", handle: "Reuters", channelId: "UChqUTb7kYRX8-EiaN3XFrSQ", region: "world" },
  { publisher: "The Guardian", handle: "guardiannews", channelId: "UCIRYBXDze5krPDzAEOxFGVA", region: "world", countries: ["gb"] },
  { publisher: "CNBC", handle: "CNBC", channelId: "UCvJJ_dzjViJCoLf5uKUTwoA", region: "world", countries: ["us"] },
  { publisher: "Bloomberg Television", handle: "markets", channelId: "UCIALMKvObZNtJ6AmdCLP7Lg", region: "world", countries: ["us"] },
  { publisher: "Africanews", handle: "africanews", channelId: "UC1_E8NeF5QHY2dtdLRBCCLA", region: "africa" },

  // ---- United States ------------------------------------------------------------
  { publisher: "NBC News", handle: "NBCNews", channelId: "UCeY0bbntWzzVIaj2z3QigXg", region: "americas", countries: ["us"] },
  { publisher: "ABC News", handle: "ABCNews", channelId: "UCBi2mrWuNuyYy4gbM6fU18Q", region: "americas", countries: ["us"] },
  { publisher: "CBS News", handle: "CBSNews", channelId: "UC8p1vwvWtl6T73JiExfWs1g", region: "americas", countries: ["us"] },
  { publisher: "Fox News", handle: "FoxNews", channelId: "UCXIJgqnII2ZOINSWNOGFThA", region: "americas", countries: ["us"] },
  { publisher: "NPR", handle: "NPR", channelId: "UCJnS2EsPfv46u1JR8cnD0NA", region: "americas", countries: ["us"] },

  // ---- Canada -------------------------------------------------------------------
  { publisher: "CBC News", handle: "CBCNews", channelId: "UCuFFtHWoLl5fauMMD5Ww2jA", region: "americas", countries: ["ca"] },
  { publisher: "Global News", handle: "globalnews", channelId: "UChLtXXpo4Ge1ReTEboVvTDg", region: "americas", countries: ["ca"] },

  // ---- United Kingdom -----------------------------------------------------------
  { publisher: "Sky News", handle: "SkyNews", channelId: "UCoMdktPbSTixAyNGwb-UYkQ", region: "europe", countries: ["gb"] },
  { publisher: "ITV News", handle: "itvnews", channelId: "UCFQgi22Ht00CpaOQLtvZx2A", region: "europe", countries: ["gb"] },
  { publisher: "The Telegraph", handle: "telegraph", channelId: "UCPgLNge0xqQHWM5B5EFH9Cg", region: "europe", countries: ["gb"] },

  // ---- Europe -------------------------------------------------------------------
  { publisher: "SRF News", handle: "srfnews", channelId: "UCqdXpIZSamBceDmH8uOoTHA", region: "europe", countries: ["ch"] },
  { publisher: "SWI swissinfo.ch", handle: "swissinfo", channelId: "UCveNXE52LrCUmzelRMYS7NQ", region: "europe", countries: ["ch"] },
  { publisher: "euronews", handle: "euronews", channelId: "UCSrZ3UV4jOidv8ppoVuvW9Q", region: "europe" },
  { publisher: "tagesschau", handle: "tagesschau", channelId: "UC5NOEUbkLheQcaaRldYW5GA", region: "europe", countries: ["de"], language: "de" },
  { publisher: "franceinfo", handle: "franceinfo", channelId: "UCO6K_kkdP-lnSCiO3tPx7WA", region: "europe", countries: ["fr"], language: "fr" },

  // ---- Middle East --------------------------------------------------------------
  // Gulf News has no findable YouTube channel — the handles it is credited with on the
  // web resolve either to nothing or to an unrelated Arabic bulletin — so the UAE rail is
  // carried by the other three Emirati newsrooms instead of a wrong channel.
  { publisher: "Khaleej Times", handle: "KhaleejTimes", channelId: "UCaeG9NIqdx-xcZGt7ETfkpA", region: "middle-east", countries: ["ae"] },
  { publisher: "The National", handle: "thenationalnews", channelId: "UC6V13T-dU0k5ixFo6lgOpHg", region: "middle-east", countries: ["ae"] },
  { publisher: "Dubai Eye 103.8", handle: "DubaiEye1038", channelId: "UCewun-cMyUcaG3Jf4zVgahw", region: "middle-east", countries: ["ae"] },
  { publisher: "Al Arabiya English", handle: "AlArabiyaEnglish", channelId: "UCIZJ9a6P_nxCFJTmL0gh_IQ", region: "middle-east", countries: ["sa", "ae"] },

  // ---- South and East Asia ------------------------------------------------------
  { publisher: "NDTV", handle: "NDTV", channelId: "UCZFMm1mMw0F81Z37aaEzTUA", region: "asia", countries: ["in"] },
  { publisher: "India Today", handle: "IndiaToday", channelId: "UCYPvAwZP8pZhSMW8qs7cVCw", region: "asia", countries: ["in"] },
  { publisher: "WION", handle: "WION", channelId: "UC_gUM8rL-Lrg6O3adPW9K1g", region: "asia", countries: ["in"] },
  { publisher: "Hindustan Times", handle: "htdigital", channelId: "UCC3YhicbmrsVdwE5YJWh02A", region: "asia", countries: ["in"] },
  { publisher: "Firstpost", handle: "Firstpost", channelId: "UCz8QaiQxApLq8sLNcszYyJw", region: "asia", countries: ["in"] },
  { publisher: "CNA", handle: "ChannelNewsAsia", channelId: "UC83jt4dlz1Gjl58fzQrrKZg", region: "asia", countries: ["sg"] },
  { publisher: "NHK WORLD-JAPAN", handle: "nhkworldjapan", channelId: "UCSPEjw8F2nQDtmUKPFNF7_A", region: "asia", countries: ["jp"] },

  // ---- Oceania ------------------------------------------------------------------
  { publisher: "ABC News (Australia)", handle: "abcnewsaustralia", channelId: "UCVgO39Bk5sMo66-6o6Spn6Q", region: "oceania", countries: ["au"] },
  { publisher: "9 News Australia", handle: "9NewsAUS", channelId: "UCIYLOcEUX6TbBo7HQVF2PKA", region: "oceania", countries: ["au"] },

  // ---- Non-English broadcasters -----------------------------------------------
  // So the reading language decides the video rail as well as the article deck. Every
  // handle below was resolved against live YouTube before being added.
  { publisher: "Al Jazeera Arabic", handle: "aljazeera", channelId: "UCfiwzLy-8yKzIbsmZTzxDgw", region: "middle-east", language: "ar" },
  { publisher: "Sky News Arabia", handle: "skynewsarabia", channelId: "UCIJXOvggjKtCagMfxvcCzAA", region: "middle-east", countries: ["ae"], language: "ar" },
  { publisher: "BBC News Arabic", handle: "bbcnewsarabic", channelId: "UCelk6aHijZq-GJBBB9YpReA", region: "middle-east", language: "ar" },

  { publisher: "DW Deutsch", handle: "dwdeutsch", channelId: "UCMIgOXM2JEQ2Pv2d0_PVfcg", region: "europe", countries: ["de"], language: "de" },
  { publisher: "ZDFheute", handle: "ZDFheute", channelId: "UCeqKIgPQfNInOswGRWt48kQ", region: "europe", countries: ["de"], language: "de" },

  { publisher: "FRANCE 24", handle: "FRANCE24", channelId: "UCCCPCZNChQdGa9EkATeye4g", region: "europe", countries: ["fr"], language: "fr" },

  { publisher: "DW Español", handle: "dwespanol", channelId: "UCT4Jg8h03dD0iN3Pb5L0PMA", region: "europe", language: "es" },
  { publisher: "RTVE Noticias", handle: "rtvenoticias", channelId: "UC7QZIf0dta-XPXsp9Hv4dTw", region: "europe", countries: ["es"], language: "es" },
  { publisher: "laSexta", handle: "lasexta", channelId: "UCh1OgMIWOlDBhFEYL3DHWjQ", region: "europe", countries: ["es"], language: "es" },

  { publisher: "Rai News", handle: "rainews", channelId: "UCxqR9g_1XlnfrqwHK9viwCw", region: "europe", countries: ["it"], language: "it" },

  { publisher: "CNN Brasil", handle: "CNNbrasil", channelId: "UCvdwhh_fDyWccR42-rReZLw", region: "americas", countries: ["br"], language: "pt" },
  { publisher: "RTP", handle: "rtp", channelId: "UCWPpeeDOykyH5ducPITCDPw", region: "europe", countries: ["pt"], language: "pt" },

  { publisher: "NOS", handle: "NOS", channelId: "UC5xziMuoFAOpX9mwUVhe2Jw", region: "europe", countries: ["nl"], language: "nl" },
  { publisher: "NU.nl", handle: "nunl", channelId: "UCCw1aOc9x3sEjrUzT-qmMGw", region: "europe", countries: ["nl"], language: "nl" },
];

/** Broadcasters that count as local coverage for a country. */
export function regionalVideoSources(country: string): VideoSource[] {
  return VIDEO_SOURCES.filter((source) => source.countries?.includes(country));
}

/**
 * Every channel broadcasting in `language`, falling back to English when the catalogue
 * carries none — an empty rail is a worse answer than one in the wrong language.
 */
function videoSourcesInLanguage(language: string): VideoSource[] {
  const matching = VIDEO_SOURCES.filter((source) => videoLanguageOf(source) === language);
  return matching.length > 0
    ? matching
    : VIDEO_SOURCES.filter((source) => videoLanguageOf(source) === DEFAULT_VIDEO_LANGUAGE);
}

/**
 * Every broadcaster, with the reader's own ahead of the rest — then their wider region,
 * then everyone else. A country with only one or two channels still fills a scrollable
 * rail this way instead of running out after three videos.
 */
export function videoSourcesFor(country?: string, language: string = DEFAULT_VIDEO_LANGUAGE): VideoSource[] {
  const pool = videoSourcesInLanguage(language);
  if (!country) return pool;

  const local = pool.filter((source) => source.countries?.includes(country));
  if (local.length === 0) return pool;

  const regions = new Set(local.map((source) => source.region));
  const nearby = pool.filter(
    (source) => !source.countries?.includes(country) && regions.has(source.region)
  );
  const rest = pool.filter(
    (source) => !source.countries?.includes(country) && !regions.has(source.region)
  );

  return [...local, ...nearby, ...rest];
}
