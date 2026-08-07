# SwissSig backend

Auth, saved articles and the news feed for the SwissSig iOS app.
Node + TypeScript + Express + Prisma + PostgreSQL.

## Running locally

```bash
npm install
cp .env.example .env        # then fill in the values
npx prisma migrate dev
npm run dev                 # http://localhost:4000
```

```bash
npm run build               # compile to dist/
npm start                   # run the compiled build
npm test                    # jest
```

## Environment

See `.env.example`. Only three are required: `DATABASE_URL`, `JWT_SECRET` and `PORT`.

`NEWS_API_KEY` is **optional**. The feed is served from publisher RSS, which has no key and
no request quota; a NewsAPI key only adds extra depth once those feeds are read out. The
app works without one.

`APPLE_CLIENT_IDS` and `GOOGLE_CLIENT_IDS` are the values an identity token's `aud` claim is
checked against. Leave one empty and that sign-in method fails closed with
`PROVIDER_NOT_CONFIGURED` rather than skipping the check.

## API

| Method | Path | Auth | Purpose |
|---|---|---|---|
| `POST` | `/api/auth/signup` | — | Create an account |
| `POST` | `/api/auth/login` | — | Email + password sign-in |
| `POST` | `/api/auth/apple` | — | Sign in with Apple identity token |
| `POST` | `/api/auth/google` | — | Google identity token |
| `GET` | `/api/auth/me` | Bearer | Restore the signed-in profile |
| `DELETE` | `/api/auth/me` | Bearer | Delete the account |
| `GET` | `/api/news` | Bearer | Paged feed |
| `GET/POST/DELETE` | `/api/saved/liked`, `/api/saved/disliked` | Bearer | Saved articles |
| `GET` | `/health` | — | Liveness probe |

`/api/news` takes `page`, `pageSize`, `topic`, `country` and `language`. `topic` is one of
`top`, `business`, `technology`, `crypto`, `world`, `science` or `local`.

## How the feed works

Publisher RSS is the primary source — around 40 feeds, unmetered, no key. NewsAPI is used
only to extend the tail once RSS is exhausted, because its developer plan allows just 100
requests per day and running the feed on it alone meant the app stopped loading entirely
once that ran out.

Feeds are cached per source (10 min) and per assembled pool (5 min), with the last good
result kept indefinitely so a network outage serves stale news rather than an error. The
cache is warmed in the background at boot.

## Security notes

- Identity tokens are verified against the provider's JWKS: signature, issuer, audience,
  and RS256 pinned. Nothing in the request body is trusted.
- Accounts key on the provider's `sub`, not email — Apple relays and can change addresses.
- Login is rate limited per IP **and** per email address.
- Sign-in failures are indistinguishable between "wrong password" and "no such account", so
  the endpoint cannot be used to enumerate registered addresses.
- Never commit `.env`. It is git-ignored and docker-ignored.
