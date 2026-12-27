#!/usr/bin/env bash
# Builds the site and copies it to ios/www/, which Xcode bundles into the app.
set -euo pipefail

cd "$(dirname "$0")/../.."

# Without it the multiplayer games look for a server at arcade://app/mp, which
# can never exist, and nothing says so until two kids try to play each other.
case "${MP_SERVER_URL:-}" in
  https://* | wss://*) ;;
  *)
    cat >&2 <<MESSAGE
MP_SERVER_URL must be set to the multiplayer server's https:// or wss:// address (got: "${MP_SERVER_URL:-}").
It is baked into the games at build time. Use the value of the MP_SERVER_URL
repository variable: gh variable get MP_SERVER_URL
MESSAGE
    exit 1
    ;;
esac

# The build reads it under Vite's name, as in .github/workflows/deploy.yml.
VITE_MP_SERVER_URL="$MP_SERVER_URL" node scripts/build-all.js

mkdir -p ios/www
rsync -a --delete --delete-excluded --exclude=/sw.js --exclude=/_headers dist/ ios/www/
echo "Copied dist/ to ios/www/ ($(du -sh ios/www | cut -f1 | tr -d ' '))"
