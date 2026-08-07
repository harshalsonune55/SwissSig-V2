/**
 * The publisher feeds SwissSig reads from.
 *
 * These exist because the NewsAPI developer plan allows only 100 requests per 24 hours,
 * which a handful of readers exhaust in minutes — after which the feed simply stopped
 * loading. Publisher RSS is unmetered and is the channel publishers themselves offer for
 * headline syndication, so it can carry the feed on its own and keep paging indefinitely.
 *
 * Every URL here was reachable and returning items when added. A feed that later dies
 * degrades to an empty page rather than an error (see rssProvider), so a dead entry
 * costs breadth, never availability.
 */

export interface FeedSource {
  /** Publisher name shown on the card. Taken from here rather than the feed's own
   *  <title>, which is often decorated ("BBC News - World"). */
  publisher: string;
  url: string;
  /** Canonical SwissSig categories this source feeds. */
  categories: NewsTopic[];
  /** ISO-3166-1 alpha-2 codes this source counts as local coverage for. */
  countries?: string[];
  /**
   * ISO 639-1 language this publisher writes in. Omitted means English, which is what the
   * original catalogue was entirely made of.
   */
  language?: string;
}

export const DEFAULT_LANGUAGE = "en";

export function languageOf(source: FeedSource): string {
  return source.language ?? DEFAULT_LANGUAGE;
}

/**
 * Categories the product actually distinguishes. The old chip list mapped Markets,
 * Economy and Money all onto NewsAPI's single "business" value, so three chips returned
 * identical stories; these are the divisions the sources can genuinely support.
 */
export type NewsTopic = "top" | "business" | "technology" | "crypto" | "world" | "science";

export const NEWS_TOPICS: NewsTopic[] = ["top", "business", "technology", "crypto", "world", "science"];

export function isNewsTopic(value: string): value is NewsTopic {
  return (NEWS_TOPICS as string[]).includes(value);
}

/** NewsAPI only understands its own fixed category list; several topics collapse. */
export function newsApiCategoryFor(topic: NewsTopic): string | undefined {
  switch (topic) {
    case "business":
      return "business";
    case "technology":
    case "crypto":
      return "technology";
    case "science":
      return "science";
    case "world":
    case "top":
      return "general";
  }
}

/** Extra `everything` search terms used to separate topics NewsAPI lumps together. */
export function newsApiQueryFor(topic: NewsTopic): string | undefined {
  return topic === "crypto" ? "crypto OR bitcoin OR ethereum" : undefined;
}

export const FEED_SOURCES: FeedSource[] = [
  // ---- World and general news -------------------------------------------------
  { publisher: "BBC News", url: "https://feeds.bbci.co.uk/news/rss.xml", categories: ["top"] },
  { publisher: "BBC News", url: "https://feeds.bbci.co.uk/news/world/rss.xml", categories: ["top", "world"] },
  { publisher: "The Guardian", url: "https://www.theguardian.com/world/rss", categories: ["top", "world"] },
  { publisher: "Al Jazeera", url: "https://www.aljazeera.com/xml/rss/all.xml", categories: ["top", "world"] },
  { publisher: "NPR", url: "https://feeds.npr.org/1001/rss.xml", categories: ["top"], countries: ["us"] },
  { publisher: "Sky News", url: "https://feeds.skynews.com/feeds/rss/world.xml", categories: ["world"], countries: ["gb"] },
  { publisher: "Deutsche Welle", url: "https://rss.dw.com/rdf/rss-en-world", categories: ["world"], countries: ["de"] },
  { publisher: "France 24", url: "https://www.france24.com/en/rss", categories: ["world"], countries: ["fr"] },
  { publisher: "CBC News", url: "https://www.cbc.ca/webfeed/rss/rss-world", categories: ["world"], countries: ["ca"] },
  { publisher: "ABC News (AU)", url: "https://www.abc.net.au/news/feed/51120/rss.xml", categories: ["world"], countries: ["au"] },
  { publisher: "CBS News", url: "https://www.cbsnews.com/latest/rss/world", categories: ["world"], countries: ["us"] },
  { publisher: "ABC News", url: "https://abcnews.go.com/abcnews/internationalheadlines", categories: ["world"], countries: ["us"] },
  { publisher: "Fox News", url: "https://moxie.foxnews.com/google-publisher/world.xml", categories: ["world"], countries: ["us"] },

  // ---- Business and markets ---------------------------------------------------
  { publisher: "CNBC", url: "https://www.cnbc.com/id/100003114/device/rss/rss.html", categories: ["top", "business"] },
  { publisher: "BBC Business", url: "https://feeds.bbci.co.uk/news/business/rss.xml", categories: ["business"] },
  { publisher: "The Guardian", url: "https://www.theguardian.com/uk/business/rss", categories: ["business"] },
  { publisher: "The Wall Street Journal", url: "https://feeds.a.dj.com/rss/RSSMarketsMain.xml", categories: ["business"] },
  { publisher: "Financial Times", url: "https://www.ft.com/rss/home", categories: ["business"] },
  { publisher: "MarketWatch", url: "https://feeds.content.dowjones.io/public/rss/mw_topstories", categories: ["business"] },
  { publisher: "Yahoo Finance", url: "https://finance.yahoo.com/news/rssindex", categories: ["business"] },
  { publisher: "Business Insider", url: "https://markets.businessinsider.com/rss/news", categories: ["business"] },

  // ---- Technology -------------------------------------------------------------
  { publisher: "The Verge", url: "https://www.theverge.com/rss/index.xml", categories: ["technology"] },
  { publisher: "Ars Technica", url: "https://feeds.arstechnica.com/arstechnica/index", categories: ["technology"] },
  { publisher: "TechCrunch", url: "https://techcrunch.com/feed/", categories: ["technology"] },
  { publisher: "WIRED", url: "https://www.wired.com/feed/rss", categories: ["technology"] },
  { publisher: "Engadget", url: "https://www.engadget.com/rss.xml", categories: ["technology"] },
  { publisher: "BBC Technology", url: "https://feeds.bbci.co.uk/news/technology/rss.xml", categories: ["technology"] },
  { publisher: "The Guardian", url: "https://www.theguardian.com/uk/technology/rss", categories: ["technology"] },
  { publisher: "MIT Technology Review", url: "https://www.technologyreview.com/feed/", categories: ["technology", "science"] },

  // ---- Crypto ----------------------------------------------------------------
  { publisher: "CoinDesk", url: "https://www.coindesk.com/arc/outboundfeeds/rss/", categories: ["crypto"] },
  { publisher: "Cointelegraph", url: "https://cointelegraph.com/rss", categories: ["crypto"] },
  { publisher: "Decrypt", url: "https://decrypt.co/feed", categories: ["crypto"] },
  { publisher: "CryptoSlate", url: "https://cryptoslate.com/feed/", categories: ["crypto"] },
  { publisher: "NewsBTC", url: "https://www.newsbtc.com/feed/", categories: ["crypto"] },
  { publisher: "AMBCrypto", url: "https://ambcrypto.com/feed/", categories: ["crypto"] },

  // ---- Science ---------------------------------------------------------------
  { publisher: "BBC Science", url: "https://feeds.bbci.co.uk/news/science_and_environment/rss.xml", categories: ["science"] },
  { publisher: "NPR Science", url: "https://feeds.npr.org/1004/rss.xml", categories: ["science"] },

  // ---- Regional --------------------------------------------------------------
  // The old feedburner URL (feeds.feedburner.com/gulfnews/uae) still answers 200 with 100
  // items, but its lastBuildDate is November 2018 and none of the items carry an image —
  // it had been quietly serving seven-year-old stories as UAE local news. These two are
  // the publishers' current feeds; both were fresh and image-complete when added.
  { publisher: "Gulf News", url: "https://gulfnews.com/feed", categories: ["top", "world"], countries: ["ae"] },
  { publisher: "The National", url: "https://www.thenationalnews.com/arc/outboundfeeds/rss/?outputType=xml", categories: ["top", "world"], countries: ["ae"] },
  { publisher: "The Times of India", url: "https://timesofindia.indiatimes.com/rssfeedstopstories.cms", categories: ["top", "world"], countries: ["in"] },
  { publisher: "NDTV", url: "https://feeds.feedburner.com/ndtvnews-top-stories", categories: ["top", "world"], countries: ["in"] },
  { publisher: "The Hindu", url: "https://www.thehindu.com/news/national/feeder/default.rss", categories: ["top", "world"], countries: ["in"] },
  { publisher: "The Local Switzerland", url: "https://www.thelocal.ch/feeds/rss.php", categories: ["top", "world"], countries: ["ch"] },
  { publisher: "Le News", url: "https://lenews.ch/feed/", categories: ["top", "world"], countries: ["ch"] },

  // ---- Non-English publishers -------------------------------------------------
  // Picking a reading language used to change nothing: every source above writes in
  // English, and the language was only ever forwarded to NewsAPI, which the feed reaches
  // rarely if at all. These make the choice real.
  //
  // Every entry was fetched before being added and kept only if it returned items *with
  // images* — the pipeline drops image-less stories, so a feed full of text contributes
  // nothing however healthy it looks. Several obvious candidates failed that bar and are
  // deliberately absent: DW's language editions carry no images, and Repubblica, Il Post,
  // Expresso, G1 and Estadão refuse the request outright.

  // Arabic
  { publisher: "BBC Arabic", url: "https://feeds.bbci.co.uk/arabic/rss.xml", categories: ["top", "world"], language: "ar" },
  { publisher: "CNN Arabic", url: "https://arabic.cnn.com/api/v1/rss/rss.xml", categories: ["top", "world"], language: "ar" },
  { publisher: "Sky News Arabia", url: "https://www.skynewsarabia.com/rss", categories: ["top", "world"], countries: ["ae"], language: "ar" },

  // German
  { publisher: "tagesschau", url: "https://www.tagesschau.de/xml/rss2/", categories: ["top", "world"], countries: ["de"], language: "de" },
  { publisher: "DER SPIEGEL", url: "https://www.spiegel.de/schlagzeilen/tops/index.rss", categories: ["top", "world"], countries: ["de"], language: "de" },
  { publisher: "ZEIT ONLINE", url: "https://newsfeed.zeit.de/index", categories: ["top", "world"], countries: ["de"], language: "de" },
  { publisher: "FAZ", url: "https://www.faz.net/rss/aktuell/", categories: ["top", "world", "business"], countries: ["de"], language: "de" },
  { publisher: "SRF News", url: "https://www.srf.ch/news/bnf/rss/1646", categories: ["top", "world"], countries: ["ch"], language: "de" },

  // French
  { publisher: "Le Monde", url: "https://www.lemonde.fr/rss/une.xml", categories: ["top", "world"], countries: ["fr"], language: "fr" },
  { publisher: "FRANCE 24", url: "https://www.france24.com/fr/rss", categories: ["top", "world"], countries: ["fr"], language: "fr" },
  { publisher: "Le Figaro", url: "https://www.lefigaro.fr/rss/figaro_actualites.xml", categories: ["top", "world", "business"], countries: ["fr"], language: "fr" },
  { publisher: "RFI", url: "https://www.rfi.fr/fr/rss", categories: ["top", "world"], countries: ["fr"], language: "fr" },

  // Spanish
  { publisher: "El País", url: "https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/portada", categories: ["top", "world"], countries: ["es"], language: "es" },
  { publisher: "El Mundo", url: "https://e00-elmundo.uecdn.es/elmundo/rss/portada.xml", categories: ["top", "world"], countries: ["es"], language: "es" },
  { publisher: "BBC Mundo", url: "https://feeds.bbci.co.uk/mundo/rss.xml", categories: ["top", "world"], language: "es" },
  { publisher: "Clarín", url: "https://www.clarin.com/rss/lo-ultimo/", categories: ["top", "world"], countries: ["ar"], language: "es" },

  // Italian
  { publisher: "Corriere della Sera", url: "https://xml2.corriereobjects.it/rss/homepage.xml", categories: ["top", "world"], countries: ["it"], language: "it" },
  { publisher: "Il Sole 24 Ore", url: "https://www.ilsole24ore.com/rss/italia.xml", categories: ["top", "business"], countries: ["it"], language: "it" },
  { publisher: "Rai News", url: "https://www.rainews.it/rss/tutti", categories: ["top", "world"], countries: ["it"], language: "it" },
  { publisher: "TGCOM24", url: "https://www.tgcom24.mediaset.it/rss/homepage.xml", categories: ["top", "world"], countries: ["it"], language: "it" },
  { publisher: "Il Fatto Quotidiano", url: "https://www.ilfattoquotidiano.it/feed/", categories: ["top"], countries: ["it"], language: "it" },

  // Portuguese
  { publisher: "Observador", url: "https://observador.pt/feed/", categories: ["top", "world"], countries: ["pt"], language: "pt" },
  { publisher: "RTP Notícias", url: "https://www.rtp.pt/noticias/rss", categories: ["top", "world"], countries: ["pt"], language: "pt" },
  { publisher: "CNN Brasil", url: "https://www.cnnbrasil.com.br/feed/", categories: ["top", "world"], countries: ["br"], language: "pt" },

  // Dutch
  { publisher: "NOS", url: "https://feeds.nos.nl/nosnieuwsalgemeen", categories: ["top", "world"], countries: ["nl"], language: "nl" },
  { publisher: "NU.nl", url: "https://www.nu.nl/rss/Algemeen", categories: ["top"], countries: ["nl"], language: "nl" },
  { publisher: "de Volkskrant", url: "https://www.volkskrant.nl/voorpagina/rss.xml", categories: ["top", "world"], countries: ["nl"], language: "nl" },
  { publisher: "NRC", url: "https://www.nrc.nl/rss/", categories: ["top", "world"], countries: ["nl"], language: "nl" },
];

/**
 * Every publisher writing in `language`.
 *
 * A language the catalogue does not carry falls back to English rather than to nothing:
 * an empty feed is a worse answer than a feed in the wrong language, and the client only
 * ever asks for the eight it offers.
 */
function sourcesInLanguage(language: string): FeedSource[] {
  const matching = FEED_SOURCES.filter((source) => languageOf(source) === language);
  return matching.length > 0 ? matching : FEED_SOURCES.filter((source) => languageOf(source) === DEFAULT_LANGUAGE);
}

/**
 * Sources for a topic in the reader's language, with their own country first so local
 * coverage leads the feed rather than being buried behind international wires.
 *
 * The language filter is absolute — picking Arabic must not mix English stories back in.
 * The topic filter is not: outside English the catalogue is a handful of general
 * newsrooms, so a narrow topic like crypto would otherwise come back empty. When a topic
 * has no publishers in that language the whole roster for it is used instead, which keeps
 * the promise the language switch makes while still filling the page.
 */
export function sourcesFor(topic: NewsTopic, country?: string, language: string = DEFAULT_LANGUAGE): FeedSource[] {
  const inLanguage = sourcesInLanguage(language);
  const byTopic = inLanguage.filter((source) => source.categories.includes(topic));
  const matching = byTopic.length > 0 ? byTopic : inLanguage;

  if (!country) return matching;

  const local = matching.filter((source) => source.countries?.includes(country));
  const rest = matching.filter((source) => !source.countries?.includes(country));
  return [...local, ...rest];
}

/** Country-specific sources regardless of topic, for the "Local" chip. */
export function localSourcesFor(country: string, language: string = DEFAULT_LANGUAGE): FeedSource[] {
  return sourcesInLanguage(language).filter((source) => source.countries?.includes(country));
}
