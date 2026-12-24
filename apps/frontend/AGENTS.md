# Flirtual Frontend

Part of the Flirtual monorepo; see the [root AGENTS.md](../../AGENTS.md) for the overview, data
flow, environment setup, and image pipeline.

## Stack

- **Framework**: React Router 8 (SSR off, SPA mode)
- **Deployment**: Cloudflare Workers
- **State**: TanStack Query (server state), React hooks (client state)
- **API client**: `@flirtual/api-client`, generated from the API's OpenAPI document (snake_case, as the API sends it); wretch in `src/api/` for `/v1` routes without a REST one yet
- **i18n**: i18next (ICU), Weblate
- **Mobile**: Capacitor (iOS/Android); plain webview for visionOS
- **watchOS**: native SwiftUI app in `ios/App/Watch/`, embedded in the iOS app. `App/WatchSession.swift` sends the web view's API cookies to it over WatchConnectivity.
- **Routes**: file-based under `src/app/[locale]/`: `(public)/` landing; `(app)/(minimal)/` auth/onboarding; `(app)/(public)/` other unauthenticated; `(app)/(authenticated)/` main app; `.../(onboarded)/` profiles/matchmaking/messaging; `.../(moderator)/`, `(admin)/`, `(debugger)/` privileged.

## Commands

```sh
cd apps/frontend

pnpm dev                       # dev server
pnpm typegen                   # generate types
pnpm build                     # production build
pnpm build:preview [branch]    # preview-branch build
pnpm release                   # deploy (auto-detects production / main=canary / preview)
pnpm canary                    # deploy beta staging site
pnpm eslint --fix              # lint

# Mobile (Capacitor): set origin + bundle id, then sync/open/run
export VITE_ORIGIN=https://$(hostname):3000 VITE_APP_BUNDLE_ID=zone.homie.flirtual.beta  # local dev
# (local dev also needs the API started with FRONTEND_ORIGIN=https://$(hostname):3000)
# beta:  VITE_ORIGIN=https://beta.flirtual.dev VITE_APP_BUNDLE_ID=zone.homie.flirtual.beta
# prod:  VITE_ORIGIN=https://flirtu.al VITE_APP_BUNDLE_ID=zone.homie.flirtual.pwa
# An ID ending in .beta builds the Beta app.
# Gradle reads VITE_APP_BUNDLE_ID from the environment; xcodebuild needs it (and APPLE_TEAM_ID) as
# build settings, e.g. `xcodebuild ... VITE_APP_BUNDLE_ID=$VITE_APP_BUNDLE_ID`.
pnpm cap sync
pnpm cap open ios | open android | run ios | run android
```

### Adding a `VITE_*` env var

Do **all three** or the value bakes in as `undefined`:

1. `.env.example` (documents it for local dev)
2. `src/const.ts` (read via `import.meta.env.VITE_FOO`, export); brand values go in `src/brand.ts`, flags in `src/features.ts`
3. Set it as a GitHub variable on the `production` and `preview` environments. `frontend.yaml` forwards every `VITE_*` variable; the mobile workflows don't, and only see repository-level ones.

## Styling

Tailwind 4 with custom classes and variants. `src/app/index.css` loads `tailwind.config.ts` with `@config`, limits Tailwind's class scan to `src/`, and defines the breakpoints with `split:`, `tall:` and `narrow:`, in the order they override each other. Another stylesheet that uses `@apply` must be plain `.css` (Tailwind 4 doesn't process Sass) and start with `@reference` to `index.css`. Lightning CSS lowers the output to `src/targets.ts` when Vite minifies it.

- **Classes**: `bg-brand-gradient`; shadows `shadow-brand-1`/`shadow-brand-inset`/`text-shadow-brand`; fonts `font-montserrat` (headings), `font-nunito` (body); focus `focused`/`focusable`/`focusable-within`; `touch-callout-default`/`-none` (iOS); `select-children` (children selectable, off by default).
- **Variants**: `dark:`, `desktop:`, `wide:`, `tall:`, `native:` (iOS/Android app), `vision:` (visionOS), `android:` (native or web), `apple:` (iOS/visionOS/macOS, native or web), `[locale]:` (e.g. `en:`, `ja:`).
- **Split panes**: `desktop:`/`wide:` follow the screen, but in the split layout (iPad, iPhone Duo) a pane is much narrower (settings is 512px). Use them for the desktop look (card frame, shadows, spacing); switch a layout that needs room (side by side, more grid columns) on its own width instead: `@container` on the section and Tailwind's container sizes (`@lg:` is 32rem) inside it.
- **Theming**: gradient vars `--theme-1`/`--theme-2`; light/dark brand themes (emitted by `tailwind.config.ts` from the brand colours), overridden in Homie Mode (green), by Arc browser theme, or by a Premium user's profile theme (within the profile component).
- **Rich text**: Quill + sanitize-html for the bio editor.
- **twMerge()**: for conditional styling.

## Patterns

- **Utilities**: check `src/urls.ts`, `src/date.ts`, `src/utilities.ts` before adding one; put reusable helpers there.
- **Components/hooks**: prefer ours in `src/components/`, `src/hooks/` (Form, InputText/InputLabel, Button, Link/InlineLink, Image, Dialog/DrawerOrDialog/useDialog, useToasts).
- **Native**: use Capacitor APIs/plugins (preferences, clipboard, capacitor-datetime-picker).
- **API**: call the API with the functions of `@flirtual/api-client` (`listReports()`). Read with its `*Options` (`listReportsOptions()`) in `~/query`'s `useQuery` or `useSuspenseQuery`, and invalidate with its `*QueryKey()`, which matches every query under it whatever its `query`. The generated client throws the API's error body: branch on `apiErrorCode(reason)`, show it with `toasts.addError(reason)`, or translate its code with `errorText(t, code)` (`src/api/error-text.ts`). `src/api/` (wretch, auto camelCase) covers only the `/v1` routes with no REST route yet (session, auth, config, data, …); don't add to it.
- **Mutations**: `~/query`'s `useMutation` when its `mutationKey` is the query key whose data the result replaces: it runs mutations with that key one at a time and writes the result into the cache. Otherwise use TanStack's own. After a change that touches several queries, call the shared invalidation for it rather than listing keys: `unmatched(userId)` (`hooks/use-queue`), `standingChanged(userId)` (`src/moderation.ts`).
- **Data** (genders, games, reasons, …): fetched from the API's `list<File>` (`listGenders`), never bundled; each file has query options in `src/data.ts` (`gendersOptions({ locale, order })`) for `useSuspenseQuery` or a loader's `prefetchQuery`, its entries carrying their text in that locale; `select: byId` looks entries up by id. Types come from the generated client (`DataEntry<"genders">` is `Gender`); only `locales.json` is imported from `@flirtual/data` at runtime.
- **Auth**: session via TanStack Query (`useSession`, `useUser`).
- **Routing**: import from `~/i18n`, not `react-router`, for locale-aware `Navigate`/`useNavigate`/`useMatch`/`redirect`.
- **Debug panels**: DialKit switches for states that are hard to reach, for everyone in development and on previews (beta included), and in production for accounts tagged `debugger` or anyone with a translation preview on. Each lives beside what it changes: a feature mounts its own `debug-panel.tsx` with `debugPanel`, so it shows only where the feature does, and settings every page has are a `debug-section.tsx` listed in `src/components/debug/panels.tsx`, whose folder holds only the shared parts. States shown there come from fixtures (a `fixtures.ts` beside the panel, people from `src/fixtures/people`, a JSON file and photo each, whose BlurHash is computed on import), not the API. Add one when you build a new state.

### Translations (i18next)

All user-facing text goes through i18next; add ICU keys to `messages/en.json` only. Weblate
(project `flirtual`: components `flirtual`, `data/<name>` for each data file, `notifications`, `glossary`) owns every
other locale's file, so never hand-edit `messages/<locale>.json`, `packages/data/content/<name>.<locale>.json` or
non-English `.po` files. After adding or changing keys, run `/translate`: it writes context for
the new keys, drafts translations of new or changed English with the translator agents, and
uploads them to Weblate as "needs editing" after you approve, replacing any translation of the
old English. It first asks whether to bill the drafting to Claude Code or to an Anthropic API key
(`i18n/scripts/translate-api.ts`, with an optional spend limit).

Each locale loads from `src/i18n/locales/<locale>.ts`, which re-exports its `messages/<locale>.json`
and Uppy's strings for it, so both arrive as one chunk. A new locale needs one of these modules.

`apps/frontend/.env.weblate` (git-ignored) holds `WEBLATE_URL`, `WEBLATE_PROJECT` and
`WEBLATE_TOKEN` (a project-scoped `wlp_` token). Translation tooling lives in `i18n/`:
`context.json` (per-key context), `style/` (style guide per locale, `glossary.json`),
`translate.lock.json`, and `scripts/`:

```sh
cd apps/frontend
/translate                      # incremental: new or changed keys, all target locales
/translate incremental ja,ko    # specific locales
/translate context              # refresh context, ask open questions, sync explanations

node i18n/scripts/validate.ts <drafts.json> --locale ja      # ICU, placeholders, plurals, glossary
node i18n/scripts/context.ts status                           # context coverage
node --env-file=.env.weblate i18n/scripts/weblate.ts pull   # Weblate state → i18n/.staging
```

Writes to Weblate (`weblate.ts`, `screenshots.ts upload`) are dry runs unless given `--apply`.

A few strings live outside Weblate and are edited by hand in every language: the notification
strings the OS shows by device language (`ios/App/App/Localizable.xcstrings`, Android's
`res/values-*/strings.xml`), and the chat emoji picker's Korean and Swedish interface text
(`src/components/chat/emoji-i18n/`). The picker's other languages come from `emoji-picker-element`,
and `emoji-locale.ts` maps each app locale to its text and emoji data.

The watch app bundles `messages/` and reads it at runtime: its own strings live under `watch`, but it also reuses top-level keys and data entries' names. Grep `ios/App/Watch/` before renaming or removing a key. Its `t()` fills `{name}` placeholders, ICU `select` and empty `<name/>` tags, and drops other tags but keeps their contents, so strings it uses can't rely on ICU plurals.

```tsx
const { t } = useTranslation();
t("foo");
t("items_count", { count: 5 });

<Trans i18nKey="bar" components={{ link: <InlineLink href={urls.example} /> }} />;
```
