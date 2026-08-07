export interface ArticleDTO {
  id: string;
  title: string;
  description: string | null;
  url: string;
  urlToImage: string | null;
  sourceName: string | null;
  author: string | null;
  publishedAt: string;
}

/**
 * A vertical news clip. Separate from ArticleDTO because the client plays it rather than
 * reading it: `videoId` is what the embedded player needs, and there is no headline photo
 * to lead a card with — only a poster frame behind the player.
 */
export interface VideoDTO {
  id: string;
  /** YouTube's 11-character video id, handed straight to the embedded player. */
  videoId: string;
  title: string;
  description: string | null;
  /** Canonical watch page, for "open in YouTube" and sharing. */
  url: string;
  thumbnailUrl: string | null;
  publisher: string;
  channelUrl: string | null;
  /** ISO-3166-1 alpha-2 of the broadcaster, when it is a regional one. */
  country: string | null;
  region: string;
  publishedAt: string;
}

/** A hackathon listing, normalised from Devpost's public index. */
export interface HackathonDTO {
  id: string;
  title: string;
  url: string;
  /** Human-readable submission window, e.g. "Dec 11 - 15, 2026". */
  dates: string;
  thumbnailUrl: string | null;
  location: string;
  isOnline: boolean;
  /** Total prize pool, already stripped of Devpost's markup. */
  prize: string | null;
  participants: number;
  /** "open" means submissions are being accepted now. */
  state: "open" | "upcoming";
  organization: string | null;
  themes: string[];
  timeLeft: string | null;
  /// Which index this listing came from, shown on the card.
  source: string;
}

export class ApiError extends Error {
  status: number;
  code: string;
  fields?: Record<string, string>;

  constructor(status: number, code: string, message: string, fields?: Record<string, string>) {
    super(message);
    this.status = status;
    this.code = code;
    this.fields = fields;
  }
}

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      userId?: string;
      userEmail?: string;
    }
  }
}
