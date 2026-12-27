# Flirtual API

Part of the Flirtual monorepo; see the [root AGENTS.md](../../AGENTS.md) for the overview, data
flow, and environment setup.

## Stack

- **Framework**: Phoenix 1.7 (Bandit)
- **Database**: PostgreSQL, through Ash resources (AshPostgres)
- **Matchmaking**: Manticore
- **Jobs**: Oban
- **i18n**: Gettext for emails and push notifications (`priv/gettext`). The data's text is ICU MessageFormat, like the frontend's: `Flirtual.ICU` formats it with `localize_mf1` and binds `brand_name` in every message.
- **Auth**: an AshAuthentication token (`Flirtual.Accounts.Sessions`) in the Plug session cookie; email/username+password, passkey (WebAuthn), OAuth; email verification for new login locations; JWT for confirmation links and Canny SSO.
- **Push**: APNS + FCM via Pigeon; tokens synced to TalkJS, which sends message notifications unless TalkJS is unset and `Flirtual.Chat` sends them (see the root AGENTS.md).
- **Integrations**: Chargebee (web pay), RevenueCat (mobile pay; Stripe deprecated), TalkJS (messaging), Listmonk (newsletters), VRChat (worlds/invites), OpenAI (bio moderation, translating mod messages).
- **Key contexts**: `Accounts`/`Profiles` (Ash: accounts, auth, notifications, profiles); `Matchmaking`/`Search` (Ash domains: queue, likes and passes, blocks; Manticore via `ash_manticore`); `Talkjs`/`Conversation`/`Chat` (messaging); `Flag`/`Hash`/`Disposable`/`IpAddress`/`OpenAI`/`Turnstile` (moderation/security); `Subscription`/`Plan`/`Billing` (Ash: plans, entitlements, Chargebee and RevenueCat); `Connections` (Ash: OAuth).

## Commands

```sh
cd apps/api

mix phx.server                 # dev server (prefix `iex -S` for a shell)
mix ecto.migrate               # run migrations (no rollbacks; see priv/repo/migrations/)
mix ash.codegen [name]         # migration for a table an Ash resource models, from its changes
mix ecto.gen.migration [name]  # hand-written migration, for tables no Ash resource models yet
mix format                     # format
mix credo                      # static analysis
mix check                      # format + credo + compile + ash.codegen --check
mix compile / mix clean        # build / clean artifacts
mix gettext.extract --merge    # extract translatable strings
```

## Patterns

- **Utilities**: check `lib/flirtual/utilities.ex` (domain) and `lib/flirtual_web/utilities.ex` (web/HTTP) before adding one; put reusable helpers there.
- **Authorization**: Ash policies decide who may do what; don't decide it in action code, changes or controllers. Every action needs a policy of its own resource (`Flirtual.PoliciesTest`): each domain's ban gate is a policy too, so an action no resource policy names is open to anyone not banned. Name system-only actions in a policy that authorizes only `AshOban.Checks.AshObanInteraction`, and call them with `authorize?: false`. A check that refuses for a reason the app shows returns its error from `strict_check` (`Checks.ActorActive`). Rate-limit spam/security-risk endpoints: an Ash action with a `rate_limit` block (`AshRateLimiter`, backend `Flirtual.RateLimiter`, key `&Flirtual.RateLimiter.per_actor/2`), which answers 429 `rate_limited`; a controller with `ExRated` directly (by IP or user id).
- **Changes**: an action's `validate` and `change` entries check and transform its input; give an action that differs by who runs it its own action and policy, not a branch in a change.
- **IDs**: encode, decode and type ID fields with `Flirtual.LegacyShortUUID` (shortuuid 2.x's encoding, as an Ash type), never `ShortUUID`, which decodes existing IDs to different UUIDs.
- **Jobs**: Oban workers in `lib/flirtual/oban_workers/`, configured in `config/runtime.exs`.
- **Encryption at rest**: `AshCloak` encrypts message text and connection tokens into `encrypted_*` columns, so SQL can't filter on them, and code that reads messages through `Repo` must `Ash.load` `:text`. Each resource's vault (`Flirtual.Vault.Messages`, `.Connections`) keys `Ecto.Encrypted` with `ENCRYPTION_KEY` and its own purpose. To rotate: deploy the new key in `PREVIOUS_ENCRYPTION_KEYS`; then make it `ENCRYPTION_KEY`, with the old key in `PREVIOUS_ENCRYPTION_KEYS`, and deploy; re-encrypt every stored value without going through `:revise` (it bumps `version`); and drop the old key once no `connection_removed` job queued before the swap is left, since their args hold tokens encrypted with it.
- **Sessions**: the cookie is `FlirtualWeb.Session`; `FlirtualWeb.Authentication` reads the token in it (`user_token`), converts a pre-token cookie (`token`, a `sessions` row) in place, and slides its 45-day expiry. **Errors**: `FlirtualWeb.ErrorHelpers`.
- **Native clients**: code in the bundle reloads with a deploy; native code only updates from the stores, so the `/v1` paths it calls stay in `FlirtualWeb.LegacyController` (notification replies) until old builds age out. The watchOS app (`apps/frontend/ios/App/Watch/API.swift`) is the exception: its `/v1` session, user and conversation routes are gone, and nothing is preserved for it.
- **Legacy jobs**: `lib/flirtual/oban_workers/legacy.ex` keeps the names of workers the Ash move removed, so jobs queued before it still run; delete it once `oban_jobs` holds none of theirs.

## Matchmaking

Two modes, each with its own queue:
- **Date** (`:love`): dates; full filters/factors, Like button.
- **Homie** (`:friend`): friends; no gender/age filters, mostly random order, Homie button.
- Switching modes keeps the viewed profile (`?user=`) so you can Like a Homie-found profile or Homie a Date-found one. A `love` like plus a `friend` like still matches (as `:friend`). With Homie Mode off, every `friend` like counts as a `love` like (`Matchmaking.enabled_kind/1`).

### Search (Manticore)

`Flirtual.Search` is an Ash domain whose one resource, `Search.Profile`, is a Manticore document on `packages/ash_manticore` (`Search.Repo`, MyXQL, port 9306). One table (`profiles_v2`, named in config) holds profile content only. `Search.bootstrap/0` schedules the `:reindex_if_empty` action at boot, and AshOban runs it every 5 minutes too: it creates the table and rebuilds it from Postgres when empty (nothing there needs preserving). `Search.Document` builds a user's document. Gotcha: Manticore `int` is unsigned, so any possibly-negative column must be a signed `bigint`.

`Matchmaking.Query` builds the query as data (hard filters + weighted factors, no SQL); the `:prospects` read (`Search.Profile.Prospects`) turns it into Ash filters and sorts by the `score` calculation (`Search.Score`). Factors match namespaced tokens in the `boosts` field (`attr:`, `lf:`, `cust:`, `lang:`, `rel:`, `country:`, `monopoly:`, `domsub:`).

**Upkeep**: the index follows the `user_changed` signal (`Flirtual.Accounts.Signals`, payload `user_id`), emitted by the writes themselves (`emit` in the action) or, outside Ash, by `Accounts.user_changed/2`. Its listeners run in Oban after the change commits: `Search.Profile :sync` reindexes the user, or removes them once they aren't visible, `Prospect :forget_hidden` drops a hidden user from everyone's queues, and `Accounts.ThirdPartySync` updates their Listmonk subscriber and TalkJS user when those are configured. Emit it after any write that changes what other areas copy or whether the user is visible. Session upkeep emits `user_returned` instead (`Accounts.user_returned/2`), heard only by search, so coming back reindexes `active_at` without calling Listmonk or TalkJS.

### Exclusions

The index holds no relationship state. `Query.build/3` reads the user's exclusion set (like/pass targets plus blocks both ways) and liked-me set from Postgres and inlines both per query: exclusions as `id NOT IN (...)`, the liked-you boost as `IN(id, <likers>) * like_multiplier`. Manticore parses tens of thousands of inline ids in single-digit ms, and queries only run from async recomputes, so there's no sync, staleness, or reconciliation: a like/undo/block/unblock lands on the next recompute. `like_multiplier` (candidate pickiness) is the one derived document column, computed from Postgres at index time and refreshed each recompute.

### Queue lifecycle

1. **Recompute**: the `Queue` resource's AshOban trigger `:compute` (`matchmaking` queue, unique per queue row, enqueued by `Matchmaking.enqueue_compute/2`). Triggered when ≤5 uncompleted prospects remain, on profile/preference/filter updates, or after the daily reset while serving fallback. Protected rows survive: current head, next 2, and last completed prospect (undo anchor). Preference/filter updates first prune to current profile + undo anchor (`Matchmaking.refresh_queues/2`) so free users can't farm profiles. Both are listeners on `Queue`: `filters_changed` runs `:refresh`, and `matching_changed` (`Flirtual.Profiles.Signals`; outside Ash, `Profiles.matching_changed/2`) runs `:recompute`. Neither listens to `user_changed`, which every settings write emits. Date Mode isn't computed until the user has said whom they want to meet: signup saves the profile first, and an empty preference would queue everyone.
2. **Prospects** (`prospects`): ordered by `position`; `completed_at` marks acted rows; `fallback` marks relaxed results (primary always sorts first).
3. **Fallback** (Date only): when hard filters run dry, age + advanced filters relax into soft factors (age closeness, advanced as boosts); gender stays mutual. Response carries `notice: "fallback"` until dismissed (`DELETE /v2/matchmaking/queues/:kind/notice`); re-arms only on filter updates (`queues.fallback_notified_at` vs `filters_updated_at`).
4. **Endpoint** (`GET /v2/matchmaking/queues/:kind`, `Queue :current`): returns `{previous, next: [≤3 ids], fallback, notice, limits, can_undo, pending}`. Frontend renders previous/current/next optimistically and polls while `pending`.
5. **Like/Pass** (`POST /v2/matchmaking/queues/:kind/responses {type, target_id, source}`, `LikesAndPasses :respond`): any readable target works (cross-mode/guest profiles get a prospect row on the spot so undo works). Completes the prospect in the acted mode, deletes it from the other. The action is DB-only; a match emits `Matchmaking.Signals :users_matched`, whose listener (`:notify_match`) opens the conversation and notifies afterward (fast match popup).
6. **Undo** (`DELETE /v2/matchmaking/queues/:kind/responses/last`, `:undo`): restores the last completed prospect to the head and deletes its `likes_and_passes` row (refunding limits). One undo in a row (`queues.undone`, re-armed by the next action). Undoing a match, or unmatching (`DELETE /v2/relationships/:user_id/match`), emits `:users_unmatched`, whose listener (`:close_conversation`) closes the conversation unless they've matched again since.
7. **Likes You** (`GET /v2/relationships/likes`, Premium; `GET /v2/relationships/likes/summary` for everyone): unrequited likes (they liked you, you haven't responded); blurred avatars for free users; responds via the same `POST /v2/matchmaking/queues/:kind/responses`.
8. **Blocks** (`POST` and `DELETE /v2/relationships/:user_id/block`): forget the pair's answers and prospects both ways and close their conversation.

Account state is a policy: deactivated users can't use any of these, and like/pass/undo/skip also need any moderator message acknowledged (`Checks.ActorActive`, `Checks.ActorAcknowledged`); both answer `forbidden`. Refusals the client acts on (`out_of_likes`, `out_of_browses`, `already_blocked`, …) are `Matchmaking.Refused` codes.

### Hard filters

Date primary query: gender is the only mutual filter (candidate matches my preference AND is looking for my gender); my age range is a hard filter on candidates, but whether I'm in their range is a scoring factor; my advanced filters are hard (not mutual). Homie ignores gender/age/advanced entirely (age closeness is a factor instead).

### Advanced filters (`profile_advanced_filters`, Date only, Premium-gated)

Per-category include/exclude tag lists: gender, sexuality, interest, game, platform (an id from the data file of the same name), country, language (a code). The dropdown (`advanced-filter-select.tsx`) groups options under fixed-order headings (VR platforms, accessories, language, country, gender, sexuality, looking-for, relationship-type, popular interest, interest, game, personality, role, kink) with jump chevrons and a Premium badge on gated groups. Options keep their `order`; "only want to see" hoists the user's own tags to the top (except accessory/gender); typing flattens the list and appends the category per tag. "Popular interest" = the Popular interest-category; VR platforms/accessories split via the platform's `kind`. Looking-for (relationships), relationship-type (monopoly), personality (Big Five poles, from openness/conscientiousness/agreeableness signs) and role (domsub, NSFW) are value-backed, matched against `boosts` tokens; all four are Premium. Free users get genders, languages, Popular-category interests, and VR platforms (headset-kind); everything else is Premium. Editing bumps `queues.filters_updated_at` and refreshes both queues, keeping the current profile on top.

### Scoring factors (Date, base weight × Premium custom weight)

Likes-you 40, interests 3/5/20 by strength, custom interests 25, games 1, location composite 40 (country/geo/timezone rescaled, plus same-country compensation when geo/timezone missing), monopoly 5, relationships 2, domsub 3 (NSFW), languages 1, kinks 2 (NSFW), personality 4.5×3 traits, reverse-age 10 (candidate's range includes me: full inside, halving per 3 years outside), activity decay 40 (halving per 14 days idle), random 1. Homie: likes-you, interests, custom interests, games, languages, personality, age closeness 30 (full inside my range, halving per 3 years outside) + reverse-age 10, activity, random 15.

### Daily limits (non-subscribers, per mode, counters on `queues`)

- Browses (like/homie + pass) 30/day; likes/homies 15/day (lazy reset 9am UTC via `queues.reset_at`; errors `out_of_browses`/`out_of_likes`).
- Blocking a queued prospect spends a pass in each queue they appeared in.
- Incomplete profiles (not visible to others): 15 browses / 7 likes total across modes, lifetime (`users.likes_count/passes_count`, not undo-refunded).
- Premium is unlimited; undo refunds the daily counters.

## Moderation

`Flirtual.Moderation` is an Ash domain served under `/v2` (code interfaces such as
`Moderation.ban_user/4`, `Moderation.review_report/2`); its policies are the only access rules,
covered by `test/flirtual/moderation/policy_test.exs`.

- **Standing** (`Moderation.Standing`, the `users` row): `moderation_status` is a state machine
  (`active`, `shadowbanned`, `banned`) held in step with `banned_at` and the shadowban timestamps
  by a check constraint. Ban (profile hidden, app locked to the banned screen); shadowban
  (`indef_shadowbanned_at`, hidden from matchmaking); warn (`moderator_message`, shown until
  acknowledged, optionally shadowbanned until then); payments ban; note and tags (mod-only).
  Moderators act, never on themselves; a review account can't be banned; unbans, payments bans
  and tags are admin-only.
- **Reports** (`Moderation.Report`): predefined reasons + optional message/images, `open` →
  `reviewed`; two open reports from different people auto-shadowban the target until reviews
  leave fewer than two. Nobody reads or reviews a report against themselves.
- **User search**: `Standing.search` (moderators), behind `/search`.
- **Flags** (`Moderation.Flag`, checks in `Flirtual.Flag`): keyword/phrase patterns for
  bios/names/custom interests, AI bio flags, disposable/blocked/flagged email domains,
  registration honeypot, an 18–18 age range, and flagged countries; run on profile updates via
  `Flag.check_profile_flags/2`.
- **Moderation events** (`Moderation.Event`): every action and flag writes a `moderation_events`
  row. Lifting one adds its own row *and* stamps `revoked_at`/`revoked_by` on the original, so
  `active` means "still standing". Moderators review flags and acknowledgements from the Mod
  Queue (`/mod`). Reports aren't duplicated here. A flag identical to one since the user's last
  `warn_acknowledged` is dropped (no event, no Discord) via `Moderation.flag_repeated/3`.
- **Hashes** (`Flirtual.Hash`): track prior usernames, display names, Discord/VRChat connections, IPv4, IPv6 /48 blocks, devices, etc. to catch duplicates/ban evasion. Dropped when a non-banned account is deleted, kept (with `user_id`, and `suspended_url` pointing at the ban message) when a banned one is — so a `user_id` here need not still resolve.
- **Banned accounts still sign in.** A ban keeps its sessions. Every Ash domain but the public
  `Catalog` and `Support` has a policy (`Checks.ActorNotBanned`) that refuses a banned actor,
  except for the actions it lists: appealing and verifying their age. It passes no actor and
  AshOban's jobs, leaving visitors to each resource's own policies; AshRest answers a refusal
  without an actor 401 `unauthenticated`. Chat refuses unacknowledged warnings with
  `warning_unacknowledged`; matchmaking's Ash actions refuse them with a plain `forbidden`. `account_banned` and `warning_unacknowledged` are `Moderation.Errors`, which the frontend intercepts.
- **Appeals** (`Moderation.Appeal`): one per ban, `pending` → `granted` when it's lifted; filed
  as a Freshdesk ticket.
- **Age verification** (`Moderation.AgeVerification`, `Flirtual.Yoti`): an underage ban gets the
  verify flow instead of the appeal form. A Yoti check moves `pending` → `in_progress` →
  `complete`/`error`/…, refreshed on read and on Yoti's notifications (an `ash_hooks` inbound
  ledger, `AgeVerification.Receipt`, at `/v1/age-verification/notification`); a passed check
  emits `age_verification_passed`, and an underage ban made before it is lifted. Apple and
  Google age ranges are recorded as checks too (`recordAgeRange`); an upper bound under 18 bans.
  Only once: `AgeVerification.required?/1` is false if they have already passed one.
- **Announcements** (`Moderation.Announcements`): Discord messages and the appeal ticket go out
  from signal listeners run as Oban jobs, after the action commits. A moderator's ban's Discord
  post and email, and a warning's post, are delivered before it commits (`Changes.Deliver`), so
  a ban fails (`moderation_post_failed`, `ban_email_failed`) rather than go unannounced. An
  automatic underage ban (`ban_underage`, from a birthday or an age range) always commits, in
  the same transaction as the birthday that caused it; its post and email each go out in a
  listener job of their own, retried until delivered.

## Database schema

Key tables:
- **users**: email, password hash, status, timestamps, platform tokens (APNS/FCM), activity.
- **profiles** (1:1 users): display name, bio, custom interests, personality, queue counters, tags (`genders`, `interests`, `games`, `kinks`, ...: ids from packages/data; see the root AGENTS.md's Data catalog).
- **profile_images**: image metadata + moderation status (R2-stored).
- **preferences** / **preferences_email_notifications** / **preferences_push_notifications** / **preferences_privacy**: account, email, push, privacy settings.
- **profile_preferences**: matchmaking prefs (age range, "looking for" `genders` and `kinks`, etc.).
- **profile_custom_weights**: per-factor importance multipliers.
- **profile_advanced_filters**: per-category include/exclude filters.
- **likes_and_passes**: responses (type like/pass, kind love/friend).
- **prospects**: precomputed queue (position, completed_at, fallback).
- **queues**: per-user-per-mode state (recompute timestamps, fallback notice, undo latch).
- **blocks**: user blocks.
- **conversations** / **conversation_participants** / **messages** / **message_reactions**: the built-in chat (see the root AGENTS.md).
- **connections**: OAuth connection metadata (Discord, VRChat, Google, Apple, ...).
- **tokens**: AshAuthentication's tokens; a session is one of purpose `user`, by `jti`. **sessions**: pre-token sessions, kept until they expire so their cookies convert. **user_passkeys**: WebAuthn credentials. **logins**: attempt history. **verifications**: email codes for new login locations.
- **reports**: reasons, messages, evidence images. **flags**: keyword/domain patterns. **hashes**: historical hashes for duplicate detection.
- **moderation_events**: audit log of bans, shadowbans, warns, payments bans, flags and image actions; no user FK, so a banned account's record outlives it. Deleting an non-banned account (self, inactivity or admin) erases its events and retained images.
- **age_verifications**: Yoti sessions and results, plus Apple/Google age-range reports. **age_verification_receipts**: Yoti's notifications. **appeals**: one per ban.
- **profile_prompts**: prompt responses.
- **entitlements**: Chargebee/RevenueCat data (Stripe deprecated); `plan_id` is a plan's id in
  packages/data's `plans.json`.

## Production

### API

Fly app `flirtual` at `https://api.flirtu.al` (not `.com`); REST under `/v2`, webhooks and the legacy paths under `/v1` (`lib/flirtual_web/router.ex`).

Health: `GET /v1/health?check=<type>` where `<type>` is `api`, `database`, `matchmaking`, `notifications`, or `tunnel` (default `api`); returns `200 {"status":"ok"}` or `503 {"status":"error"}`. A down dependency is 503, not 500: `database`/`notifications` hit `Repo` and rescue `DBConnection.ConnectionError`; `matchmaking` calls `Search.healthy?/0` against Manticore (boolean, not raise); `tunnel` asks cloudflared's `/ready` and is always ok without `TUNNEL_TOKEN`. `fly.toml` runs it as a top-level check, which deploys wait for but which doesn't affect routing. No way to force 503 in prod without a real outage; reproduce locally by stopping the dependency (e.g. `?check=database` with Postgres down).

### Database (`flirtual-db`)

Fly `postgres-flex` (17.7) HA cluster in `iad`, org `flirtual`: primary + streaming standby, both `performance-4x`, **16 GB RAM** (resized 2026-06-01 from 8 GB). The app connects via `flirtual-db.flycast:5432` → each node's HAProxy → the current primary on `:5433`. The app does **not** use the standby.

The dev `postgres` pins in the root `compose.yaml` and `dev.sh` are tracked against `flyio/postgres-flex`, not Docker Hub, so Renovate proposes them only when Fly ships a new cluster image. Moving the cluster itself is the manual upgrade below.

**Restarting the primary** (resize, PG upgrade, restart-only GUCs) causes an outage. Never restart the *active* primary; move the primary role to the standby first via a graceful repmgr switchover.

- **Do NOT `fly pg failover`**: broken on this unmanaged cluster; errors `no active leader found` and bounces HAProxy on both nodes, a 1-2 min outage (`... dropped from queue`) without completing.
- **Do NOT `fly machine update --vm-memory` the active primary**: the restart leaves ~25 s with no primary.

Zero-(minimal-)downtime resize:

```bash
# 1. Resize the STANDBY first — zero app impact (app only talks to the primary).
fly machine update <standby-id> --vm-memory <MB> -a flirtual-db -y
#    wait until it rejoins streaming at 0 lag (see "checks" below)

# 2. GRACEFUL switchover: promote the resized standby, cleanly demote the old primary.
#    Run from the STANDBY, as the postgres user. ALWAYS --dry-run first.
fly ssh console -a flirtual-db --machine <standby-id> -qC \
  "su postgres -c 'repmgr -f /data/repmgr.conf standby switchover --dry-run --siblings-follow'"
#    expect: "prerequisites for executing STANDBY SWITCHOVER are met" — then drop --dry-run.

# 3. Resize the OLD primary (now a standby) — zero app impact.
fly machine update <old-primary-id> --vm-memory <MB> -a flirtual-db -y

# 4. (optional) switch back with another `repmgr standby switchover`.
```

A graceful switchover cuts the no-primary window to a few seconds, but still severs pooled connections for ~1-2 s (old primary `pg_ctl -m fast stop`, HAProxy re-routes, Postgrex reconnects). Truly invisible cutover also needs app-side retry on transient DB disconnects, a session-preserving pooler (PgCat/PgBouncer PAUSE/RESUME), or Fly Managed Postgres (`fly mpg`).

**repmgr notes** (run as postgres, `su postgres -c '...'`; it refuses root; config `/data/repmgr.conf`):
- Cluster state: `fly ssh console -a flirtual-db --machine <id> -qC "su postgres -c 'repmgr -f /data/repmgr.conf cluster show'"`
- Remove stale ghost primary rows (they break `fly pg failover`): `repmgr -f /data/repmgr.conf primary unregister --node-id=<id>`.

**Checks:**
- Replication lag (on primary, `:5433`): `select application_name, state, pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn) from pg_stat_replication;` (require 0 bytes before switchover).
- Role: `psql ... :5433 -tAc 'select pg_is_in_recovery()'` (`f` = primary, `t` = standby).
- App health after: watch `fly.app.name:flirtual` logs for `Sent 200` vs `dropped from queue` / `tcp recv` (see the team's prod-access notes for Fly/VictoriaLogs).
