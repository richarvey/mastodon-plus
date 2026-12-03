#!/usr/bin/env bash
# shellcheck disable=SC2154  # mastodon_commit, birdui_commit, tags come from the sourced resolver output
# Manual build, for when CI is not an option. Does the same as
# .forgejo/workflows/build.yml but in one multi-arch buildx run (arm64 or
# amd64 will be emulated with QEMU on a single-arch machine, which is slow).
#
#   ./build.sh                 build newest Mastodon + newest Bird UI, load locally
#   PUSH=true ./build.sh       ...and push all tags (run `docker login` first)
#
# Takes the same environment variables as scripts/resolve-versions.sh
# (IMAGE, MASTODON_VERSION, BIRDUI_REF, BIRDUI_TRACK) and BIRDUI_OPTIONS.

set -euo pipefail
cd "$(dirname "$0")"

OUT=$(mktemp)
trap 'rm -f "$OUT"' EXIT
FORCE=true GITHUB_OUTPUT="$OUT" bash scripts/resolve-versions.sh
# shellcheck disable=SC1090
source "$OUT"

bash scripts/prepare-source.sh "$mastodon_commit" "$birdui_commit" build

args=()
IFS=',' read -ra tag_list <<< "$tags"
for t in "${tag_list[@]}"; do args+=(--tag "$t"); done

if [ "${PUSH:-false}" = "true" ]; then
  docker buildx build --platform linux/amd64,linux/arm64 --push \
    --build-arg SOURCE_COMMIT="$mastodon_commit" "${args[@]}" build/mastodon
else
  docker buildx build --load \
    --build-arg SOURCE_COMMIT="$mastodon_commit" "${args[@]}" build/mastodon
fi
