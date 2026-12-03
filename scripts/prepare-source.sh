#!/usr/bin/env bash
# Fetch Mastodon and Bird UI at the given commits and install Bird UI into the
# Mastodon tree using rolle's own install script, ready for `docker build`.
#
# Usage: scripts/prepare-source.sh <mastodon-ref> <birdui-ref> [workdir]
#   refs may be tags, branches or full commit SHAs.
#
# Environment:
#   BIRDUI_OPTIONS  flags for install-to-mastodon.sh
#                   (default "--default --variations": Bird UI is the server's
#                   default theme and the accessible variants are offered)
#
# Result: <workdir>/mastodon is a patched Mastodon source tree.

set -euo pipefail

MASTODON_REF="${1:?mastodon ref required}"
BIRDUI_REF="${2:?bird ui ref required}"
WORKDIR="${3:-build}"
MASTODON_REPO="${MASTODON_REPO:-https://github.com/mastodon/mastodon}"
BIRDUI_REPO="${BIRDUI_REPO:-https://github.com/rollecode/mastodon-bird-ui}"
BIRDUI_OPTIONS="${BIRDUI_OPTIONS:---default --variations}"

# Shallow-fetch one ref into a fresh directory.
fetch() {
  local repo="$1" ref="$2" dir="$3"
  rm -rf "$dir"
  git init -q "$dir"
  git -C "$dir" remote add origin "$repo"
  git -C "$dir" fetch -q --depth 1 origin "$ref"
  git -C "$dir" -c advice.detachedHead=false checkout -q FETCH_HEAD
  echo "$repo @ $ref -> $(git -C "$dir" rev-parse HEAD)"
}

mkdir -p "$WORKDIR"
fetch "$MASTODON_REPO" "$MASTODON_REF" "$WORKDIR/mastodon"
fetch "$BIRDUI_REPO"   "$BIRDUI_REF"   "$WORKDIR/mastodon-bird-ui"

# Run as an ordinary user, the script only chowns when a `mastodon` user exists.
# shellcheck disable=SC2086
bash "$WORKDIR/mastodon-bird-ui/scripts/install-to-mastodon.sh" \
  --path "$WORKDIR/mastodon" $BIRDUI_OPTIONS </dev/null

echo
echo "Patched files:"
git -C "$WORKDIR/mastodon" status --short
