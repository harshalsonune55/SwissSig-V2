/**
 * Minimal RSS 2.0 / Atom 1.0 reader.
 *
 * Deliberately dependency-free. News feeds only ever need a handful of fields
 * (headline, link, summary, image, timestamp) and adding an XML library for that
 * would mean another install step for anyone building the backend. The trade-off is
 * that this is a tolerant scanner rather than a real parser: it looks for the tags it
 * wants and ignores everything else, which is exactly the behaviour we want when a
 * publisher emits slightly malformed markup.
 */

export interface RawFeedItem {
  title: string;
  link: string;
  description: string | null;
  imageUrl: string | null;
  publishedAt: string | null;
  author: string | null;
}

const NAMED_ENTITIES: Record<string, string> = {
  amp: "&",
  lt: "<",
  gt: ">",
  quot: '"',
  apos: "'",
  nbsp: " ",
  ldquo: "“",
  rdquo: "”",
  lsquo: "‘",
  rsquo: "’",
  mdash: "—",
  ndash: "–",
  hellip: "…",
  eacute: "é",
  egrave: "è",
  agrave: "à",
  ccedil: "ç",
  uuml: "ü",
  ouml: "ö",
  auml: "ä",
  pound: "£",
  euro: "€",
  copy: "©",
  reg: "®",
  trade: "™",
  deg: "°",
};

/**
 * Feeds are frequently double-encoded — a CDATA block containing `&amp;lt;p&amp;gt;` —
 * so decoding runs twice. Any further nesting is vanishingly rare and left alone.
 */
export function decodeEntities(input: string): string {
  let out = input;
  for (let pass = 0; pass < 2; pass += 1) {
    out = out.replace(/&(#x?[0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);/g, (match, body: string) => {
      if (body.startsWith("#x") || body.startsWith("#X")) {
        const code = Number.parseInt(body.slice(2), 16);
        return Number.isFinite(code) ? String.fromCodePoint(code) : match;
      }
      if (body.startsWith("#")) {
        const code = Number.parseInt(body.slice(1), 10);
        return Number.isFinite(code) ? String.fromCodePoint(code) : match;
      }
      const named = NAMED_ENTITIES[body.toLowerCase()];
      return named ?? match;
    });
  }
  return out;
}

/**
 * Recognised HTML tags only. A blanket `<[^>]*>` would also eat prose such as
 * "profits rose 5 &lt; 10 percent" once the entities around it were decoded.
 */
const HTML_TAG_PATTERN =
  /<\/?(?:p|br|hr|a|img|div|span|strong|em|b|i|u|s|ul|ol|li|dl|dt|dd|h[1-6]|figure|figcaption|iframe|script|style|blockquote|table|thead|tbody|tfoot|tr|td|th|pre|code|small|sub|sup|section|article|header|footer|main|aside|nav|video|audio|source|picture|font|center|time|cite|q|abbr|mark|noscript)\b[^>]*>/gi;

function removeTags(input: string): string {
  return input
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(HTML_TAG_PATTERN, " ");
}

/**
 * Summaries arrive as HTML fragments; the app renders plain text.
 *
 * Publishers deliver that markup either inside CDATA (literal tags) or entity-escaped
 * (`&lt;p&gt;`), and some double-escape it — so tags are removed on both sides of
 * decoding rather than only before it.
 */
function stripHtml(input: string): string {
  return decodeEntities(removeTags(decodeEntities(removeTags(input))))
    .replace(/\s+/g, " ")
    .trim();
}

function unwrapCdata(input: string): string {
  const match = input.match(/^\s*<!\[CDATA\[([\s\S]*?)\]\]>\s*$/);
  return match ? match[1] : input;
}

/**
 * Text content of the first `<name>` element in `block`. Namespaced tags are matched on
 * their full name (`media:content`), so callers must pass the name as it appears.
 */
function tagText(block: string, name: string): string | null {
  const pattern = new RegExp(`<${name}(?:\\s[^>]*)?>([\\s\\S]*?)<\\/${name}>`, "i");
  const match = block.match(pattern);
  if (!match) return null;
  const raw = unwrapCdata(match[1]);
  const text = stripHtml(raw);
  return text.length > 0 ? text : null;
}

/** Value of one attribute on the first matching (possibly self-closing) element. */
function attrOf(block: string, tag: string, attr: string): string | null {
  const pattern = new RegExp(`<${tag}(\\s[^>]*?)\\/?>`, "i");
  const match = block.match(pattern);
  if (!match) return null;
  const attrMatch = match[1].match(new RegExp(`${attr}\\s*=\\s*["']([^"']+)["']`, "i"));
  return attrMatch ? decodeEntities(attrMatch[1]) : null;
}

/** Every occurrence of a self-closing/void element, so we can compare candidates. */
function allElements(block: string, tag: string): string[] {
  const pattern = new RegExp(`<${tag}(?:\\s[^>]*?)?\\/?>`, "gi");
  return block.match(pattern) ?? [];
}

function attrInElement(element: string, attr: string): string | null {
  const match = element.match(new RegExp(`${attr}\\s*=\\s*["']([^"']+)["']`, "i"));
  return match ? decodeEntities(match[1]) : null;
}

function isLikelyImage(url: string): boolean {
  return /^https?:\/\//i.test(url) && !/\.(mp3|mp4|m4a|mpga|wav|pdf)(\?|$)/i.test(url);
}

/**
 * Publishers advertise artwork in at least four different ways, and several emit
 * multiple sizes of the same picture. Prefer the widest `media:content`, because the
 * card shows a large hero image and upscaling a 140px thumbnail looks broken.
 */
function extractImage(block: string): string | null {
  const candidates: { url: string; width: number }[] = [];

  for (const tag of ["media:content", "media:thumbnail", "enclosure", "image"]) {
    for (const element of allElements(block, tag)) {
      const url = attrInElement(element, "url") ?? attrInElement(element, "href");
      if (!url || !isLikelyImage(url)) continue;
      const type = attrInElement(element, "type") ?? "";
      const medium = attrInElement(element, "medium") ?? "";
      if (type && !type.startsWith("image/")) continue;
      if (medium && medium !== "image") continue;
      candidates.push({ url, width: Number(attrInElement(element, "width") ?? 0) || 0 });
    }
  }

  if (candidates.length > 0) {
    candidates.sort((a, b) => b.width - a.width);
    return candidates[0].url;
  }

  // Nothing declared: fall back to the first <img> inside the summary markup. Decoded
  // first because that markup is often entity-escaped rather than wrapped in CDATA.
  const inline = decodeEntities(block).match(/<img[^>]+src\s*=\s*["']([^"']+)["']/i);
  if (inline) {
    const url = decodeEntities(inline[1]);
    if (isLikelyImage(url)) return url;
  }

  return null;
}

/** Atom links are an element list; the article itself is `rel="alternate"` (or bare). */
function extractAtomLink(block: string): string | null {
  const links = allElements(block, "link");
  let fallback: string | null = null;

  for (const element of links) {
    const href = attrInElement(element, "href");
    if (!href) continue;
    const rel = attrInElement(element, "rel");
    if (rel === "alternate" || rel === null) return href;
    if (!fallback) fallback = href;
  }

  return fallback;
}

/**
 * Atom nests the byline as `<author><name>…</name></author>`, while RSS puts plain text
 * (often an email address) directly in `<author>`. Reading `<name>` from the whole item
 * would risk picking up an unrelated element, so it is only looked for inside `<author>`.
 */
function extractAuthor(block: string): string | null {
  const creator = tagText(block, "dc:creator");
  if (creator) return creator;

  const authorMatch = block.match(/<author(?:\s[^>]*)?>([\s\S]*?)<\/author>/i);
  if (!authorMatch) return null;

  const inner = authorMatch[1];
  const named = inner.match(/<name(?:\s[^>]*)?>([\s\S]*?)<\/name>/i);
  const text = stripHtml(unwrapCdata(named ? named[1] : inner));
  return text.length > 0 ? text : null;
}

function normaliseDate(raw: string | null): string | null {
  if (!raw) return null;
  const parsed = new Date(raw);
  return Number.isNaN(parsed.getTime()) ? null : parsed.toISOString();
}

function parseBlock(block: string, isAtom: boolean): RawFeedItem | null {
  const title = tagText(block, "title");
  const link = isAtom ? extractAtomLink(block) : tagText(block, "link") ?? attrOf(block, "link", "href");

  if (!title || !link || !/^https?:\/\//i.test(link)) return null;

  const description =
    tagText(block, "description") ??
    tagText(block, "summary") ??
    tagText(block, "content:encoded") ??
    tagText(block, "content") ??
    // YouTube (and other Media RSS publishers) carry the blurb here and leave the Atom
    // <content> element out entirely.
    tagText(block, "media:description");

  const publishedAt = normaliseDate(
    tagText(block, "pubDate") ?? tagText(block, "published") ?? tagText(block, "updated") ?? tagText(block, "dc:date")
  );

  const author = extractAuthor(block);

  return {
    title,
    link: link.trim(),
    // A summary that merely repeats the headline adds nothing to the card.
    description: description && description !== title ? description : null,
    imageUrl: extractImage(block),
    publishedAt,
    author,
  };
}

export function parseFeed(xml: string): RawFeedItem[] {
  const itemBlocks = xml.match(/<item(?:\s[^>]*)?>[\s\S]*?<\/item>/gi);
  const blocks = itemBlocks ?? xml.match(/<entry(?:\s[^>]*)?>[\s\S]*?<\/entry>/gi) ?? [];
  const isAtom = !itemBlocks;

  const items: RawFeedItem[] = [];
  for (const block of blocks) {
    const item = parseBlock(block, isAtom);
    if (item) items.push(item);
  }
  return items;
}
