# Moving Flirtual's API onto Ash

Approved 2026-12-05. Every Ecto schema, context write, Bodyguard policy, Oban worker
and Manticore query in `apps/api` becomes Ash; the wire format is redesigned, and the frontend
moves from wretch and hand-written `src/api/*.ts` to a client generated from OpenAPI.

## What there is

About 32k lines: 38 schema files over ~40 tables, ~152 `/v1` routes in 28 controllers, 27 Oban
workers, Bodyguard policies with `Policy.transform`, Manticore behind raw SphinxQL. The frontend's
API layer is ~1,800 lines in `apps/frontend/src/api`. The watch only calls `session`. Tests cover
chat, phone login and data; nothing covers policies, matchmaking, moderation, payments or
profiles.

## Sources read

- Usage rules shipped by ash (all 16 topics), ash_postgres (9), ash_phoenix, reactor, spark,
  ash_oban (8), ash_authentication, ash_typescript, ash_hooks, ash_onetime, ash_credo; Ash's
  "Working with LLMs" guide; the `Ash.DataLayer` behaviour.
- The rules say: logic in actions, code interfaces on domains, signals for cross-resource
  reactions, `after_transaction` for external calls, atomic changes by default, generators first,
  `Ash.Generator` and `Ash.can?` in tests.

## Stack

| Concern             | Package                                                                 | Why                                                                                                                                                                                                           |
| ------------------- | ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Resources, policies | ash, ash_postgres                                                       | as the spike                                                                                                                                                                                                  |
| HTTP + OpenAPI      | **ash_rest** (ours)                                                     | plain JSON, OpenAPI 3.1 with named operation ids for Hey API                                                                                                                                                  |
| Frontend client     | Hey API `@hey-api/openapi-ts` + `@tanstack/react-query` plugin          | generates `getUserOptions()` etc. from operation ids; `useSuspenseQuery(getUserOptions(...))`                                                                                                                 |
| Watch               | swift-openapi-generator, same spec                                      | one contract for every client                                                                                                                                                                                 |
| Jobs, cron          | **ash_oban**                                                            | triggers and scheduled actions replace the 27 workers; `AshOban.Signals` runs signal listeners as jobs                                                                                                        |
| Fan-out             | **Ash signals**                                                         | replace `ObanWorkers.update_user`: `user_changed` → search index, TalkJS, Listmonk, Chargebee, queue listeners, each in its own job                                                                           |
| Search              | **ash_manticore** (new package)                                         | a data layer for Manticore: the search document is a resource, matchmaking is a read action                                                                                                                   |
| Auth                | **ash_authentication**                                                  | strategies (password, magic link, Apple, Google, OIDC/OAuth2 built in; passkey and phone as custom strategies, candidates to upstream) and its token sessions; old sessions convert on first use (decision 8) |
| Lifecycles          | ash_state_machine                                                       | user status, reports, age verification, appeals                                                                                                                                                               |
| Webhooks in         | ash_hooks                                                               | verified, deduplicated Chargebee, RevenueCat and Yoti receipts                                                                                                                                                |
| Secrets at rest     | ash_cloak                                                               | OAuth tokens on connections                                                                                                                                                                                   |
| Ids                 | ash_shortuuid (ours)                                                    | `Flirtual.LegacyShortUUID`                                                                                                                                                                                    |
| Lint                | ash_credo                                                               | in `mix check`                                                                                                                                                                                                |
| Dropped             | ash_graphql, ash_json_api, ash_typescript, bodyguard, `Flirtual.Policy` | one interface                                                                                                                                                                                                 |

Evaluate when we get there, not adopted up front: ash_rate_limiter (login, signup, reports),
ash_onetime (idempotent message send; chat already dedupes), ash_archival (deactivation).

## Decisions

1. **The wire format is designed, not inherited.** snake_case JSON, as Ash names attributes and
   actions (no renaming layer), one resource shape per type,
   ids as legacy ShortUUIDs, errors as AshRest's `{errors: [{code, message, fields}]}`. Each
   operation id is `<verb><Resource>` from the action (`getUser`, `updateProfile`,
   `listMatches`, `respondToProspect`), since it becomes the frontend's function name.
2. **The OpenAPI spec tells the truth about visibility.** A field behind a field policy is
   nullable in the schema, and a forbidden one comes back `null`, so generated types never claim
   a value the viewer can't see. This is AshRest work (step 0), and the gap AshTypescript and
   AshJsonApi both have today.
3. **Domains by business area**: `Accounts`, `Profiles`, `Media`, `Connections`, `Matchmaking`,
   `Chat`, `Moderation`, `Billing`, `Support`, `Search`.
4. **Ash owns migrations from step 0.** Model each table fully, baseline snapshots from the live
   schema, and from then on `mix ash.codegen`. Schema cleanups the old wire format forced (the
   `relationships` column, mixed naming) become ordinary migrations.
5. **External calls leave transactions.** Today `Users.create` and `delete` call TalkJS and
   Listmonk inside `Repo.transaction`. They become signal listeners delivered by AshOban, retried
   on their own, so a provider outage no longer fails or blocks a signup.
6. **What Ash can't express is an action's implementation, never a side path**: chat `seq` with
   `FOR UPDATE`, queue counters, pg_trgm ordering, image hash distance, `Popularity`. Prefer
   atomic changes and custom expressions first; manual actions only where those can't.
7. **Realtime stays on Phoenix channels**, which call the same actions with the socket's actor;
   OpenAPI doesn't describe them.
8. **Nobody gets logged out; old sessions convert themselves.** Sessions move to
   AshAuthentication's own: tokens with `store_all_tokens?` (so sessions can be listed and
   revoked), stored by `store_in_session` under `"user_token"` in the same signed `session`
   cookie (`FlirtualWeb.Session`'s key, salt, domain and max age stay).
   - A legacy plug runs before AshAuthentication's `load_from_session`: a cookie that still
     holds the old `"token"` and no `"user_token"` is looked up by its SHA-256 hash in
     `sessions`. If found, it mints a token for that user (carrying the old session's sudoer as
     a claim), stores it, and drops the old key, so the response rewrites the cookie in place.
     No legacy cookie, no work.
   - The legacy row isn't deleted on conversion, because the watch replays cookies it cached in
     its Keychain and may arrive with the old one after the phone converted. Each arrival converts
     again until the row expires on its own (45 days); then the plug and the `sessions` table go.
   - Sudo, login verification and device trust become AshAuthentication add-ons or claims on our
     User resource, written the Ash way rather than ported line by line.
   - A test pins it from step 0: a cookie and `sessions` row minted by today's code, checked in
     as a fixture, must authenticate, and after the first request carry a `"user_token"`.

## ash_manticore

A separate package in `packages/`, like ash_rest and ash_shortuuid.

- Built like ash_sqlite: AshSql (an `AshSql.Implementation`) builds `Ecto.Query`s, and a small
  Ecto adapter for Manticore renders them as SphinxQL, reusing MyXQL's connection and overriding
  its SQL generation where SphinxQL differs: values inlined and escaped (MyXQL's text protocol
  takes no params), upserts as `REPLACE`, an `OPTION` clause. Read and write go
  through the same `Ecto.Query` machinery AshPostgres uses, so filters, sorts and calculations
  come from AshSql rather than our own compiler.
- `Ash.DataLayer` over a MyXQL connection, issuing SphinxQL as text (Manticore speaks the MySQL
  protocol, not MySQL's SQL; `Flirtual.Search.Repo` already does this). Not a MySQL data layer:
  that would emit MySQL where SphinxQL differs (prepared statements, which is why today's repo runs `query_type: :text`), and couldn't express
  what search depends on: `multi64` MVA columns and `IN()` over them, the computed `wscore` with
  `IF`/`exp`/`RAND()`, `OPTION max_matches`, `rt` table DDL, unsigned 64-bit document ids.
- Read: filters to `WHERE` (equality, ranges, `IN`, `ANY()`/`ALL()` for MVA columns), sort, limit
  and offset, `OPTION` settings, full-text `MATCH()` and ranking as custom expressions so a
  read action can sort by a computed score.
- Write: create and upsert as `REPLACE`, update as `UPDATE` on attributes, destroy as `DELETE`,
  bulk create for reindexing.
- Manticore has its own joins, grouping and transactions (manual sections "Joining", "Grouping",
  "Transactions"), narrower than Postgres'; `can?/2` declares only what's tested, and relationships to Postgres
  resources load in a second query.
- Tested against a real Manticore in CI (Docker), not mocks.

Then `Search.Profile` is a resource on it, kept current by a `user_changed` listener, and
matchmaking's scoring (`Matchmaking.Query`) becomes the read action's preparation.

## Safety net

- **Policy tests per resource**: viewer × target → expected literal, written from today's
  Bodyguard rules before they're deleted. These replace the old differential, since the wire
  format changes.
- **Action tests**: state read back, signals emitted (`Ash.Signals.Test`), jobs enqueued.
- **ash_manticore** against a real Manticore.
- **Generated spec and client checked in CI**: `mix ash_rest.openapi --check` style gate, and
  `tsc` on the generated frontend client.

## Order

Each step lands on `main` on its own after your review.

0. **Foundations**
   - AshRest: write actions, generic actions, operation ids, OpenAPI 3.1, nullable field-policy
     fields, a CI check for the spec.
   - ash_manticore package with tests.
   - Domains, `ash_signals` compiler, AshOban with an actor persister, ash_credo, baseline
     migrations snapshots.
   - Hey API in the frontend with the TanStack Query plugin, alongside wretch until the last area
     moves.
   - Drop GraphQL, JSON:API and the spike's duplicate routes.
1. **Accounts settings**: preferences, privacy, notifications, email and password changes,
   deactivate.
2. **Profiles**: profile, prompts, preferences, custom weights, advanced filters, colors,
   personality, geolocation.
3. **Media**: images, variants, classification.
4. **Search and matchmaking**: `Search.Profile` on ash_manticore, blocks, likes and passes,
   prospects, queues, respond and undo.
5. **Connections**: OAuth linking (ash_cloak for tokens).
6. **Moderation**: suspend, shadowban, warn, notes, tags, reports, flags, hashes, appeals, age
   verification.
7. **Billing**: entitlements, reconciliation, webhooks through ash_hooks.
8. **Chat**: conversations, messages, reactions, read state, channels.
9. **Auth**: ash_authentication, passkey and phone strategies, sessions, sudo, transfers, the
   watch's session.
10. **Cleanup**: remaining workers onto AshOban, delete Ecto schemas, Bodyguard, wretch and
    `src/api`.

Each area moves its server and frontend together. After step 0, areas 1–8 depend only on the
foundations and can run in parallel sessions, each in its own worktree; 9 and 10 run last.

## Open questions for you

- AshRest as the interface, now that the frontend generates from OpenAPI? It's what it was built
  for, and we control the field-policy nullability fix there.
- ash_manticore as its own package (publishable, like the other two)?
- Parallel sessions per area after foundations, or one at a time here?
