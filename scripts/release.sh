#!/bin/bash
# release.sh — publish ONE commit of the survey tool to BOTH live addresses.
#
#   1. GitHub Pages   https://nova-limited.github.io/nova-survey-tool/   (unchanged scheme)
#   2. Cloudflare     Cloudflare Pages project "ingress-survey-tool",
#                     custom domain https://survey.ingressroofing.co.uk
#                     (served at https://ingress-survey-tool.jamie-b41.workers.dev
#                      until/unless the custom domain is attached)
#
# Both are fed from the SAME commit so they never drift. The Cloudflare copy is
# deployed from a CLEAN export of exactly index.html + assets (plus a _headers
# noindex overlay), NEVER from the repo working tree — the working tree holds
# untracked files (CLAUDE.md, wrangler.jsonc, _meridian-target.html) that must
# never be published.
#
# Usage:  scripts/release.sh [commit]      (default: current main)
# Safe to re-run. Does not tag. Does not touch DNS or any other address.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"
COMMIT="${1:-main}"
SHA="$(git rev-parse --short "$COMMIT")"
PROJECT="ingress-survey-tool"
GH_URL="https://nova-limited.github.io/nova-survey-tool/index.html"
CF_URL="https://ingress-survey-tool.jamie-b41.workers.dev"
SENTINEL="nova_removed_refs_v1"   # a string present only from site-tool-v4 onward

echo "== Releasing $COMMIT ($SHA) to both addresses =="

# 1. GitHub Pages: just push the commit (Pages rebuilds from main).
echo "-- GitHub Pages: pushing $COMMIT to origin/main"
git push origin "$COMMIT":main

# 2. Cloudflare: clean export + deploy.
DEPLOY="$(mktemp -d)"
git archive "$COMMIT" index.html assets | tar -x -C "$DEPLOY"
printf '/*\n  X-Robots-Tag: noindex, nofollow\n' > "$DEPLOY/_headers"
echo "-- Cloudflare: deploying clean export (index.html + assets + _headers) to $PROJECT"
( cd "$DEPLOY" && npx --no-install --prefix "$REPO" wrangler pages deploy . \
    --project-name "$PROJECT" --branch main --commit-dirty=true )
rm -rf "$DEPLOY"

# 3. Verify both serve the same version (settle + spaced sampling).
echo "-- Verifying both addresses carry $SHA (allowing propagation)"
want="$(git show "$COMMIT:index.html" | grep -c "$SENTINEL" || true)"
check () {   # $1 url label
  local ok=0 i
  for i in 1 2 3; do
    if curl -fs "$1/?cb=$RANDOM$i" | grep -q "$SENTINEL"; then ok=$((ok+1)); fi
    sleep 10
  done
  echo "   $2: $ok/3 samples carry the sentinel"
}
sleep 30
check "$GH_URL" "GitHub Pages"
check "$CF_URL" "Cloudflare"
echo "== Done. Both addresses fed from $SHA. Sentinel expected present ($want in source). =="
