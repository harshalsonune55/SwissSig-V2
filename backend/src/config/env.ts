import dotenv from "dotenv";

dotenv.config();

function required(name: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Missing required env var: ${name}`);
  }
  return value;
}

/**
 * Client IDs are not secrets, but they are environment-specific and they are what an
 * identity token's audience claim gets compared against — so they must be configured
 * rather than hard-coded. Accepts a comma-separated list because one project usually has
 * separate iOS and web client IDs.
 */
function idList(name: string): string[] {
  return (process.env[name] ?? "")
    .split(",")
    .map((value) => value.trim())
    .filter((value) => value.length > 0);
}

export const env = {
  port: Number(process.env.PORT ?? 4000),
  databaseUrl: required("DATABASE_URL"),
  jwtSecret: required("JWT_SECRET"),
  /**
   * Optional. The feed is served from publisher RSS, which needs no key; a NewsAPI key
   * only adds extra depth once those feeds are read out. Requiring it here meant a missing
   * or expired key stopped the whole backend from booting.
   */
  newsApiKey: process.env.NEWS_API_KEY ?? "",
  /** Apple bundle identifier(s) / Services ID(s) accepted as an identity-token audience. */
  appleClientIds: idList("APPLE_CLIENT_IDS"),
  /** Google OAuth client ID(s) accepted as an identity-token audience. */
  googleClientIds: idList("GOOGLE_CLIENT_IDS"),
  nodeEnv: process.env.NODE_ENV ?? "development",
};

export const isProduction = env.nodeEnv === "production";
