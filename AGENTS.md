# AGENTS.md

Guidance for AI coding agents (Claude Code, and any tool that reads
`AGENTS.md`) working in this repo.

The detailed, canonical guidance — repo layout, the game inventory, the build
orchestrator and its cache, the leaderboard, the multiplayer Worker, offline
(PWA) support and deployment — lives in **[CLAUDE.md](CLAUDE.md)**. Read it
first; this file is the short vendor-neutral entry point and points there so
every agent gets the same instructions without drift. If you change a
convention or a command, update `CLAUDE.md` and `AGENTS.md` together. For a
new game, follow `.claude/commands/new-game.md` end to end.

## Definition of done

Only the native app (`ios/`) has a unit-test suite. A change is complete only when these pass
locally (Node 22):

```bash
cd games/<slug> && npm ci && npm run build   # the game you touched; TS games run `tsc && vite build`, so type errors fail it
npm run build                                # from the root: changed games + landing → dist/; note the total size it prints
npm run build:force                          # instead, if you touched scripts/build-all.js, scripts/sw-template.js or landing/arcade/
npm run verify:offline                       # if you touched anything in the offline path (needs playwright installed)
npm run ios:typecheck                        # if you touched ios/ or the file types in scripts/pages-server.js (macOS only)
cd multiplayer-server && npm ci && npm run typecheck   # if you touched multiplayer-server/ or games/*/src/shared/
```

CI: `.github/workflows/preview.yml` runs on every PR. The **`preview`** job
builds everything with `node scripts/build-all.js` and deploys to
`<branch>.games-ross-dev.pages.dev`; the **`worker`** job typechecks and deploys
the preview Worker only when `multiplayer-server/` or `games/*/src/shared/`
changed. `.github/workflows/ios.yml` tests and builds the native app when `ios/`
changes. All must be green, and play the preview URL before asking for
review. A ruleset on `main` also requires the **`agent-dispatch/merge-gate`**
commit status, which the factory's merge gate sets only after the reviewer
agent has marked the PR `lgtm` and CI is green on that commit (Ross can bypass
it as admin). Merging to `main` deploys production (`deploy.yml`).

## Things to get right (the common traps)

- **Every Vite game needs `base: './'`** in its vite.config, or assets 404 when served from `/<slug>/`.
- **Adding a game is a checklist:** `games/<slug>/`, the slug in `scripts/games-list.js`, a card in `landing/index.html`, an icon in `landing/icons/<slug>.svg`. A no-build game must also be added to `staticGames` in `scripts/build-all.js`, or the build skips it with "no package.json". Leaderboard games are registered in `landing/arcade/games.js` (see `docs/leaderboard.md`).
- **The build cache hashes only `games/<slug>/`** (plus the `BUILD_ENV` vars). Code a game imports must live inside its own directory — that is why `games/air-hockey/src/shared/rules.ts` lives there and not in `multiplayer-server/`. Never edit `dist/` or `dist/sw.js` by hand.
- **Offline rules:** no external URLs (CDN scripts, Google Fonts) — self-host as in `landing/fonts.css`. Safari-only failures (redirected responses, `Range` requests) are caught only by `verify:offline`, never by a passing page load.
- **Don't add an exit or home button to a game.** `build-all.js` injects the shared *‹ Arcade* button into every built page; if it covers a control, move it with `<meta name="arcade-home-button" content="bottom-left">`.
- **Multiplayer:** the preview Worker is shared by every open PR, so a Durable Object migration in `multiplayer-server/` affects them all. `functions/` must stay at the repo root; the D1 `DB` binding is configured in the Cloudflare dashboard, not in git, and the API returns 503 without it.
- **Never run `npm run ios:publish`.** It signs and ships the native app to the family's iPads; only Ross does that. See `ios/README.md`.
