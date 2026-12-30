#!/bin/bash
# release.sh — publish ONE commit of the survey tool to its live addresses.
#
#   MAIN:     https://survey.ingressroofing.co.uk
#             served by a Cloudflare WORKER (Workers Static Assets) named
#             "ingress-survey-tool" (NOT a Pages project). It is therefore
#             updated with `wrangler deploy`, NOT `wrangler pages deploy`.
#             The workers.dev mirror is https://ingress-survey-tool.jamie-b41.workers.dev
#   FALLBACK: https://nova-limited.github.io/nova-survey-tool/   (GitHub Pages)
#
# Both are fed from the SAME commit so they never drift. The Cloudflare copy is
# deployed from a CLEAN export of exactly index.html + assets (plus a _headers
# noindex overlay), held in a SUBDIRECTORY (public/) with the wrangler config
# ABOVE it, so the config file and every other repo file (CLAUDE.md, scripts,
# docs, .git, wrangler.jsonc itself) can never be served.
#
# Verification compares the SHA-256 of the index.html actually served at each
# address against the SHA-256 of the committed file, and exits non-zero if any
# address differs after a reasonable, spaced wait. A stale copy that merely
# happens to contain a sentinel string can no longer pass.
#
# Usage:  scripts/release.sh [commit]      (default: current main)
# Safe to re-run. Does not tag. Does not touch DNS or any custom domain.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"
COMMIT="${1:-main}"
SHA="$(git rev-parse --short "$COMMIT")"
WORKER="ingress-survey-tool"
MAIN_URL="https://survey.ingressroofing.co.uk/"
WORKERS_URL="https://ingress-survey-tool.jamie-b41.workers.dev/"
GH_URL="https://nova-limited.github.io/nova-survey-tool/index.html"

echo "== Releasing $COMMIT ($SHA) to the live addresses =="

# 1. GitHub Pages (fallback): push the commit; Pages rebuilds from main.
echo "-- GitHub Pages: pushing $COMMIT to origin/main"
git push origin "$COMMIT":main

# 2. Cloudflare Worker (MAIN address): clean export into public/, config above it.
DEPLOY="$(mktemp -d)"
mkdir -p "$DEPLOY/public"
git archive "$COMMIT" index.html assets | tar -x -C "$DEPLOY/public"
printf '/*\n  X-Robots-Tag: noindex, nofollow\n' > "$DEPLOY/public/_headers"
cat > "$DEPLOY/wrangler.jsonc" <<JSON
{
  "name": "$WORKER",
  "compatibility_date": "2026-12-17",
  "assets": { "directory": "./public" }
}
JSON
echo "-- Cloudflare: wrangler deploy (Worker $WORKER); serves public/ only"
( cd "$DEPLOY" && npx --no-install wrangler deploy )
rm -rf "$DEPLOY"

# 3. Verify every address serves the EXACT committed index.html (SHA-256).
WANT="$(git show "$COMMIT:index.html" | shasum -a 256 | awk '{print $1}')"
echo "-- Verifying served SHA-256 == committed ($WANT); allowing propagation"
sleep 20
hashcheck () {   # $1 url  $2 label
  local got i
  for i in 1 2 3 4 5 6; do
    got="$(curl -fsSL "$1?cb=$RANDOM$$$i" 2>/dev/null | shasum -a 256 | awk '{print $1}')" || got=""
    if [ "$got" = "$WANT" ]; then echo "   OK    $2 (sample $i)"; return 0; fi
    sleep 15
  done
  echo "   FAIL  $2: served $got != committed $WANT"
  return 1
}
fail=0
hashcheck "$MAIN_URL"    "survey.ingressroofing.co.uk (main)"        || fail=1
hashcheck "$WORKERS_URL" "ingress-survey-tool.jamie-b41.workers.dev" || fail=1
hashcheck "$GH_URL"      "nova-limited.github.io (fallback)"         || fail=1
if [ "$fail" -ne 0 ]; then
  echo "== RELEASE VERIFICATION FAILED: an address does not serve $SHA =="
  exit 1
fi
echo "== Done. Every address serves $SHA (index.html SHA-256 $WANT). =="
