# SwissSig

iOS app (SwiftUI, `SwissSig/`) plus a Node/Express/Prisma/Postgres backend (`backend/`).
News feed, video rail, hackathon listings, and a teammate-finding feature built on top of
the hackathons.

## Orientation

- **Repo**: `grademateuae-pixel/cactus` (**private**), and it is the `origin` of this
  working copy. Work happens here now.

  Three older repos exist and none is canonical: `grademateuae-pixel/SwissSig` — the full
  history cactus was mirrored from, still present as the `swisssig` remote and identical up
  to `3b3ed74`; `firozgen2028-gif/SwissSig` (13 commits, preserved here on
  `legacy/backend-history`); and `grademateuae-pixel/Prototype_1`, which is stale but still
  public and easy to open by mistake — it shares the same `SwissSig/` + `backend/` layout,
  so check the commit count and date before believing a push is missing.
- **Production**: `https://13-53-176-182.sslip.io` — a t3.micro at `13.53.176.182`,
  Docker Compose (Postgres + API + Caddy). Key at `~/Downloads/SwissSigV2.pem`, user
  `ubuntu`.
- **Deploy**: `./scripts/deploy-backend.sh 13.53.176.182 ~/Downloads/SwissSigV2.pem`.
  Copies `backend/`, records the commit in `DEPLOYED_COMMIT`, rebuilds, health-checks.
  The box is deliberately **not** a git checkout — see "Deploy history" below.
- **Backups**: `backend/ops/backup-db.sh`, nightly at 03:15 UTC, 14 days on-box.
- **Moderation triage**: `backend/ops/review-reports.sh`, run by hand over ssh.

## Conventions that matter

- Backend layering is strict: `routes -> controllers -> services -> prisma`. Zod schemas
  live in the controller. Services are modules of exported functions.
- Authorization is done by **scoped writes** (`updateMany`/`deleteMany` with the owner in
  the `where`, then check `count === 0`), never fetch-then-check.
- iOS models **are** the DTOs; only list envelopes live in `Core/Networking/DTOs/`.
- Every paged list carries `pagingHalted`. See "The paging incident" below.
- Dates cross the wire as ISO-8601 strings and are parsed through `WireDate.parse`, which
  tries fractional and whole seconds — Postgres emits both and one formatter cannot read
  the other.

## Two incidents worth not repeating

**The paging incident.** A load-more sentinel answered every failure with another request:
1,396 calls for the same page in 16 minutes, exhausting the rate limit and taking the news
feed down with it. Every automatic repeat in this app now halts on failure and backs off.
Anything that retries on a timer must be bounded, cancelled when off-screen, and torn down
when the app backgrounds.

**The shared rate-limit bucket.** `trust proxy` was unset behind Caddy, so `req.ip` was
Caddy's address and the whole internet shared one 300-per-15-minute bucket. Fixed with
`app.set("trust proxy", 1)` — deliberately `1`, not `true`, or `X-Forwarded-For` can be
spoofed for unlimited fresh buckets. Polled endpoints are now exempt from the global
per-IP limiter and carry their own **per-user** ceilings, because two people on one wifi
otherwise starve each other.

---

# Known gaps

Everything below is known and deliberately unfinished. Ordered by what would hurt most.

## Moderation — the App Store blocker

1. **Nobody reviews reports.** They land in `ContentReport` and nothing notifies anyone.
   "Review" means running `backend/ops/review-reports.sh` over ssh if you think to.
   The cheapest fix is a webhook (Slack/Discord needs no SMTP) so a report is at least
   *known about*. Guideline 1.2 asks for "timely responses"; the auto-hide is the only
   structural answer today.
2. **Profile reports do nothing.** Recorded, never acted on. Auto-hiding a profile on
   three reports would be trivially weaponisable, so it needs a human — and there isn't
   one.
3. **Auto-hide at 3 distinct reporters is brigadeable.** Three coordinated accounts can
   hide anyone's message. Chosen deliberately (over-hiding is recoverable; leaving abuse
   up for days is not), but it is a real trade.
4. **Unhiding is a manual `psql` statement.** No appeal, and the author is never told.
5. **Support contact info is not published.** Guideline 1.2 expects it in-app and on the
   listing. Not done — this one is yours, not code.
6. **The age rating will change** on submission: user-generated content plus outbound
   WhatsApp/Instagram links means answering yes to unrestricted web access.

## Data and infrastructure

7. **Backups sit on the same disk as the database.** Protects against a bad migration or
   a bad query; useless against a dead EBS volume or a terminated instance. Off-box needs
   either S3 + IAM credentials on the box, or a scheduled pull to a Mac.
8. **The box is tight.** 908Mi RAM, 6.7G disk at ~79%. Each deploy prunes ~740MB of build
   cache to stay under. Growing the EBS volume is the durable fix and needs AWS console
   access.
9. **The WebSocket hub is in-process** (`backend/src/realtime/hub.ts`) — a `Map` of
   sockets. Correct for one Node process; silently wrong the day there are two, because
   a broadcast would only reach the process holding that socket. Redis pub/sub is the
   answer if it ever scales out.
10. **Sockets are held on a 908Mi box.** Fine at current usage; watch it.
11. **The old server (`16.171.151.48`) is still running**, still a git checkout, and holds
    the pre-migration database. It is a stale snapshot, not a live dependency — verified
    no traffic and no unique data. Terminating it needs the AWS console.
12. **`parsePositiveInt` is still duplicated** in the three original controllers. New code
    uses `src/utils/pagination.ts`; the old copies were left alone deliberately, since
    moving them is behaviour-preserving work that did not belong in a feature commit.

## Product gaps

13. **Deadline warnings only reach people on a roster.** Liked hackathons live in
    `UserDefaults` and the server has never seen them, so a liked-but-not-joined hackathon
    cannot warn you. Fixable by storing likes server-side.
14. **A card's ready-count is only live for hackathons whose sheet you have opened.**
    Others show the batch count from page load. Keeping every visible card live means
    polling `/counts` for the whole page — a lot of traffic for a decorative number.
15. **News notifications open the comment thread, not the article.** There is no articles
    table: stories live in publishers' feeds and are only snapshotted when saved, so there
    is nothing to reconstruct an article from. Would need article snapshots stored
    alongside comments.
16. **Connection notifications are not tappable.** Opening a profile needs a hackathon
    context for the per-hackathon connection state, so `TeammateProfileSheet` needs the
    same decoupling `HackathonDiscussionSheet` got.
17. **No photo upload.** Profiles use the generated `Avatar.forKey` set. Real photos need
    multipart upload, storage, serving, and image moderation — the last being a reason in
    itself to have skipped it.
18. **Per-hackathon connections cannot un-share what was already shared.** Disconnecting
    stops future sharing; it does not retract a phone number somebody wrote down. The UI
    says so, but the model implies more privacy than it delivers.

## Testing and verification

19. **No integration tests and no test-DB harness.** 53 unit tests, mostly the connection
    state machine and the two duration parsers. Everything else was verified by running
    the server and exercising it with curl — reproducible, but not automated.
20. **Client changes are verified by compilation only.** There is no simulator run in the
    loop, so every UI change needs eyes on a device. Several defects this session were
    only findable that way: an untappable cursor, a keyboard dismissing after each send,
    scroll landing before the keyboard animation finished.
21. **Dynamic Type is not honoured anywhere on the hackathons surface.** Every size is
    frozen: `AppType` (the app's type scale, in `Core/Theme/`) is built from
    `Font.system(size:weight:)`, and so are `TerminalStyle`'s three monospaced constants.
    Around a dozen `.footnote`/`.subheadline`/`.title3` call sites survived the sweep
    elsewhere in the app and *do* scale, which makes the behaviour inconsistent as well as
    absent.

    Not an oversight, but the reason it stays open is worth stating. Two things depend on
    fixed metrics today: `HackathonFeatureCardView` holds a constant `cardHeight` and lets
    the artwork absorb the slack, so a title that grows past two lines would be clipped
    rather than reflowed; and the compact row packs a title, a deadline, a prize and two
    44pt targets onto one line that already runs out of width at the default size.

    Adopting it is now a change to **one file** rather than a sweep of every screen —
    swap the constructors in `AppType` for `.system(size:weight:design:)` paired with
    `relativeTo:`, then fix the two layouts above. Centralising the scale was what bought
    that; doing it is still unbudgeted, and it needs a device to judge.

## Deploy history worth knowing

The backend was twice hot-patched in place on a server that was a git checkout, so a
`git pull` would have silently reverted a live fix. That is why `deploy-backend.sh` copies
source and removes `.git`, and why `REMOTE_DIR` is pinned — Compose derives its project
name from the directory name, and that name binds the stack to `swisssig_pgdata`. Deploying
to a different path would start a fresh project on empty volumes and the database would
look wiped.

## Local development

Postgres runs via `brew services` (starts on login — `brew services stop postgresql@16` to
undo). `backend/.env` exists locally and is gitignored. `npm run dev` on `:4000`. The app's
`API_BASE_URL` points at production in both Debug and Release; change it in
`project.pbxproj` to test against localhost, which `NSAllowsLocalNetworking` already
permits.
