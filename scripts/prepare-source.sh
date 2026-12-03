#!/usr/bin/env bash
# Fetch Mastodon and Bird UI at the given commits and install Bird UI into the
# Mastodon tree using rolle's own install script, ready for `docker build`.
#
# Usage: scripts/prepare-source.sh <mastodon-ref> <birdui-ref> [workdir]
#   refs may be tags, branches or full commit SHAs.
#
# Environment:
#   BIRDUI_OPTIONS  flags for install-to-mastodon.sh
#                   (default "--variations": stock Mastodon stays the default
#                   theme; Bird UI and its accessible variants are options.
#                   Add --default to make Bird UI the server's default)
#
# Result: <workdir>/mastodon is a patched Mastodon source tree.

set -euo pipefail

MASTODON_REF="${1:?mastodon ref required}"
BIRDUI_REF="${2:?bird ui ref required}"
WORKDIR="${3:-build}"
MASTODON_REPO="${MASTODON_REPO:-https://github.com/mastodon/mastodon}"
BIRDUI_REPO="${BIRDUI_REPO:-https://github.com/rollecode/mastodon-bird-ui}"
BIRDUI_OPTIONS="${BIRDUI_OPTIONS:---variations}"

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

# rolle's script names the themes in en.yml and fi.yml only. Other locales
# that define their own theme names (e.g. en-GB: "default: Mastodon") would
# then show Bird UI and stock Mastodon both as "Mastodon". Give every other
# locale with a themes section the English names, replacing its own.
LOCALES="$WORKDIR/mastodon/config/locales"
EN_THEMES=$(awk '/^  themes:/{f=1;next} f&&/^    /{print;next} f{exit}' "$LOCALES/en.yml")
for file in "$LOCALES"/*.yml; do
  case "$(basename "$file")" in en.yml|fi.yml) continue ;; esac
  grep -q '^  themes:' "$file" || continue
  awk -v entries="$EN_THEMES" '
    BEGIN { n = split(entries, lines, "\n")
            for (i = 1; i <= n; i++) { k = lines[i]; sub(/^ +/, "", k); sub(/:.*/, "", k); keys[k] = 1 } }
    /^  themes:/ { print; print entries; inside = 1; next }
    inside && /^    / { k = $0; sub(/^ +/, "", k); sub(/:.*/, "", k); if (k in keys) next; print; next }
    { inside = 0; print }
  ' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
  echo "Theme names set in $(basename "$file")"
done

# Our own changes to Mastodon live in patches/*.patch and are applied in
# order to every version built. git apply refuses a patch that no longer fits,
# so an upstream change stops the build instead of silently dropping a patch.
PATCH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/patches"
for patch in "$PATCH_DIR"/*.patch; do
  [ -e "$patch" ] || continue
  if ! git -C "$WORKDIR/mastodon" apply --verbose "$patch"; then
    echo "::error::$(basename "$patch") no longer applies to Mastodon $MASTODON_REF; update it" >&2
    exit 1
  fi
  echo "Applied $(basename "$patch")"
done

echo
echo "Patched files:"
git -C "$WORKDIR/mastodon" status --short
