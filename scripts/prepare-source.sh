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

# Make the post character limit configurable at boot: MAX_TOOT_CHARS in
# .env.production (same name as glitch-soc), 500 when unset or invalid.
# The web UI and apps read the limit from the instance API, so this one line
# is all that changes. Fail loudly if upstream moves it.
VALIDATOR="$WORKDIR/mastodon/app/validators/status_length_validator.rb"
if ! grep -q "^  MAX_CHARS = 500$" "$VALIDATOR"; then
  echo "::error::MAX_CHARS = 500 not found in status_length_validator.rb; update the MAX_TOOT_CHARS patch" >&2
  exit 1
fi
sed -i "s/^  MAX_CHARS = 500$/  MAX_CHARS = ENV.fetch('MAX_TOOT_CHARS', '500').to_i.then { |n| n.positive? ? n : 500 }/" "$VALIDATOR"
echo "Post character limit now read from MAX_TOOT_CHARS (default 500)"

echo
echo "Patched files:"
git -C "$WORKDIR/mastodon" status --short
