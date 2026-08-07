import { decodeEntities, parseFeed } from "../src/services/news/rssParser";

describe("decodeEntities", () => {
  it("decodes named, decimal and hex entities", () => {
    expect(decodeEntities("Tom &amp; Jerry")).toBe("Tom & Jerry");
    expect(decodeEntities("caf&#233;")).toBe("café");
    expect(decodeEntities("caf&#xe9;")).toBe("café");
  });

  it("decodes double-encoded markup, which several publishers emit", () => {
    expect(decodeEntities("&amp;lt;p&amp;gt;")).toBe("<p>");
  });

  it("leaves unknown entities alone rather than dropping them", () => {
    expect(decodeEntities("&notarealentity;")).toBe("&notarealentity;");
  });
});

describe("parseFeed - RSS 2.0", () => {
  const rss = `<?xml version="1.0"?>
    <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
      <channel>
        <title>Example News - World</title>
        <item>
          <title>Markets slip on rate fears</title>
          <link>https://example.com/story-one</link>
          <description>&lt;p&gt;Stocks fell as traders weighed the outlook.&lt;/p&gt;</description>
          <pubDate>Thu, 23 Jul 2026 14:24:01 GMT</pubDate>
          <dc:creator>Jane Doe</dc:creator>
          <media:content width="140" url="https://img.example.com/small.jpg" />
          <media:content width="1200" url="https://img.example.com/large.jpg" />
        </item>
        <item>
          <title><![CDATA[A headline in CDATA]]></title>
          <link>https://example.com/story-two</link>
          <enclosure url="https://img.example.com/enclosure.jpg" type="image/jpeg" />
        </item>
      </channel>
    </rss>`;

  it("extracts the fields the card needs", () => {
    const [first] = parseFeed(rss);
    expect(first.title).toBe("Markets slip on rate fears");
    expect(first.link).toBe("https://example.com/story-one");
    expect(first.description).toBe("Stocks fell as traders weighed the outlook.");
    expect(first.author).toBe("Jane Doe");
    expect(first.publishedAt).toBe("2026-07-23T14:24:01.000Z");
  });

  it("prefers the widest declared image so hero artwork is not upscaled", () => {
    expect(parseFeed(rss)[0].imageUrl).toBe("https://img.example.com/large.jpg");
  });

  it("unwraps CDATA titles and falls back to the enclosure for artwork", () => {
    const [, second] = parseFeed(rss);
    expect(second.title).toBe("A headline in CDATA");
    expect(second.imageUrl).toBe("https://img.example.com/enclosure.jpg");
    expect(second.description).toBeNull();
  });
});

describe("parseFeed - Atom", () => {
  const atom = `<?xml version="1.0"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <entry>
        <author><name>David Pierce</name></author>
        <title type="html"><![CDATA[The vertical video takeover]]></title>
        <link rel="shortlink" href="https://example.com/short" />
        <link rel="alternate" type="text/html" href="https://example.com/real-story" />
        <published>2026-07-26T08:00:00-04:00</published>
        <summary type="html"><![CDATA[<p>Every platform is going vertical. <img src="https://img.example.com/inline.jpg" /></p>]]></summary>
      </entry>
    </feed>`;

  it("uses the alternate link rather than the first link element", () => {
    expect(parseFeed(atom)[0].link).toBe("https://example.com/real-story");
  });

  it("reads the author name and normalises the timestamp", () => {
    const [entry] = parseFeed(atom);
    expect(entry.author).toBe("David Pierce");
    expect(entry.publishedAt).toBe("2026-07-26T12:00:00.000Z");
  });

  it("falls back to an inline image when none is declared", () => {
    expect(parseFeed(atom)[0].imageUrl).toBe("https://img.example.com/inline.jpg");
  });

  it("strips markup from the summary", () => {
    expect(parseFeed(atom)[0].description).toBe("Every platform is going vertical.");
  });
});

describe("parseFeed - bylines", () => {
  it("reads a plain RSS author element", () => {
    const xml = `<rss><channel><item>
      <title>Story</title><link>https://example.com/a</link>
      <author>newsdesk@example.com</author>
    </item></channel></rss>`;
    expect(parseFeed(xml)[0].author).toBe("newsdesk@example.com");
  });

  it("keeps prose containing a less-than sign intact", () => {
    const xml = `<rss><channel><item>
      <title>Growth came in at &lt; 2 percent</title><link>https://example.com/b</link>
      <description>Analysts expected &lt; 2 percent and got it.</description>
    </item></channel></rss>`;
    const [item] = parseFeed(xml);
    expect(item.title).toBe("Growth came in at < 2 percent");
    expect(item.description).toBe("Analysts expected < 2 percent and got it.");
  });
});

describe("parseFeed - resilience", () => {
  it("returns nothing for markup that is not a feed", () => {
    expect(parseFeed("<html><body>404 Not Found</body></html>")).toEqual([]);
  });

  it("skips items with no usable link, keeping the rest", () => {
    const xml = `<rss><channel>
      <item><title>No link here</title></item>
      <item><title>Relative link</title><link>/not-absolute</link></item>
      <item><title>Good one</title><link>https://example.com/ok</link></item>
    </channel></rss>`;
    const items = parseFeed(xml);
    expect(items).toHaveLength(1);
    expect(items[0].link).toBe("https://example.com/ok");
  });
});
