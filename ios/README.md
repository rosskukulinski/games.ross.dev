# Arcade for iPad and iPhone

The whole arcade as a native app: a small Swift shell around a `WKWebView`, with
the built site bundled inside. Every game plays with no network, from the first
launch. Only two things use the internet: the leaderboard, and playing Air Hockey
against a friend.

It isn't on the App Store. Builds are published to a self-hosted
[`ota`](https://github.com/rosskukulinski/ota) server and installed from Safari.
Splotch works the same way, and its
[DISTRIBUTION.md](https://github.com/rosskukulinski/splotch/blob/main/docs/DISTRIBUTION.md)
covers the Apple side (developer account, certificates, server setup) in detail.

## One-time setup

1. Install Xcode and XcodeGen (`brew install xcodegen`).
2. `cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig` and fill it in.
   It is gitignored, because this repo is public.
3. Register each iPad's UDID at
   [developer.apple.com → Devices](https://developer.apple.com/account/resources/devices/list).
4. `ota login`.

## Publish

```bash
export MP_SERVER_URL=$(gh variable get MP_SERVER_URL)   # baked into the games
npm run ios:publish
```

This builds the site, copies it into the app, generates the Xcode project, then
signs and uploads. On each iPad, open `https://<your ota host>/arcade` in Safari
and tap **Install**. Installing over the old version keeps saved games.

**Adding a device:** register its UDID (step 3), then publish again. A build only
runs on devices that were registered when it was made.

**Expiry:** a build stops launching when its provisioning profile expires, about a
year after publishing. From 21 days before, the app shows a banner linking to the
install page. Publishing and installing a fresh build resets the clock.

## Working on it

| Command | Does | Needs |
|---|---|---|
| `npm run ios:prepare` | Builds the site, copies `dist/` to `ios/www/` | `MP_SERVER_URL` |
| `npm run ios:project` | Generates `ios/Arcade.xcodeproj` | XcodeGen, `ios/www/` |
| `npm run ios:typecheck` | Runs the Swift tests, type-checks the app | Command Line Tools |
| `npm run ios:build-sim` | Builds for the simulator, unsigned | Xcode |

If plain `swift test` says `no such module 'Testing'`, use `npm run ios:typecheck`:
it passes the flags that the Command Line Tools need.

## How it works

`App/` is the UI. Everything that can be tested without a device is in
`Packages/ArcadeShell`.

- **Pages load from `arcade://app/`**, answered from `www/` in the app bundle by
  `SchemeHandler` and `BundleServer`. Unlike `file://`, that is a real origin, so
  absolute paths, ES modules and saved games all work. Never change it: saves are
  stored under it.
- **`/api/*` is forwarded to games.ross.dev** by `ApiProxy`. Offline, it answers
  503, which the pages already understand. Set `ARCADE_API_HOST` in
  `Local.xcconfig` to test against a preview deployment.
- **Pages are told they are installed** (`navigator.standalone`), because that is
  what makes the shared *‹ Arcade* button appear. Without it there is no way out
  of a game. The service worker API is hidden, so the "Save games for offline
  play" button never shows.
- **`alert()` and `confirm()` are drawn by the app.** A web view ignores them
  otherwise.
- **Links to anywhere else open in Safari.**
- **Debug builds can be inspected** from Safari's Develop menu.
