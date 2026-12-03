#!/usr/bin/env bash
# Work out which Mastodon and Bird UI versions to build, the image tags to
# publish, and whether a build is needed at all.
#
# A build is needed when the immutable tag for this exact pair of versions
# (e.g. v5.0.0-birdui-5.0.0-2026-12-02) is not on Docker Hub yet. That makes
# the scheduled check stateless: new upstream release -> new tag -> build.
#
# Inputs (environment, all optional):
#   IMAGE              Docker Hub image          (default richarvey/mastodon-bird-ui)
#   MASTODON_VERSION   Mastodon tag, e.g. v5.0.0 (default: newest stable release)
#   BIRDUI_REF         Bird UI tag, branch or commit to use instead of tracking
#   BIRDUI_TRACK       "release" (default) = newest stable Bird UI release
#                      "main"              = tip of Bird UI's main branch
#   FORCE              "true" to build even if the tag already exists
#
# Outputs are written as key=value lines to $GITHUB_OUTPUT (or stdout).

set -euo pipefail

IMAGE="${IMAGE:-richarvey/mastodon-bird-ui}"
MASTODON_REPO="${MASTODON_REPO:-https://github.com/mastodon/mastodon}"
BIRDUI_REPO="${BIRDUI_REPO:-https://github.com/rollecode/mastodon-bird-ui}"
MASTODON_VERSION="${MASTODON_VERSION:-}"
BIRDUI_REF="${BIRDUI_REF:-}"
BIRDUI_TRACK="${BIRDUI_TRACK:-release}"
FORCE="${FORCE:-false}"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"

log() { echo "$*" >&2; }
die() { echo "::error::$*" >&2; exit 1; }

# Print "<tag>" for every tag in a remote, peeled refs removed.
remote_tags() {
  git ls-remote --tags --refs "$1" | sed 's#.*refs/tags/##'
}

# Print the commit a ref (tag, branch or sha) points at in a remote.
resolve_commit() {
  local repo="$1" ref="$2" sha
  if [[ "$ref" =~ ^[0-9a-f]{40}$ ]]; then
    echo "$ref"; return
  fi
  # Peeled tag (^{}) first so annotated tags resolve to their commit.
  sha=$(git ls-remote "$repo" "refs/tags/${ref}^{}" "refs/tags/${ref}" "refs/heads/${ref}" \
        | awk '{print $1}' | head -n1)
  [ -n "$sha" ] || die "Could not resolve '$ref' in $repo"
  echo "$sha"
}

# --- Mastodon -------------------------------------------------------------
LATEST_MASTODON=$(remote_tags "$MASTODON_REPO" | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1)
[ -n "$LATEST_MASTODON" ] || die "No stable Mastodon release found"
MASTODON_VERSION="${MASTODON_VERSION:-$LATEST_MASTODON}"
MASTODON_COMMIT=$(resolve_commit "$MASTODON_REPO" "$MASTODON_VERSION")
MASTODON_MAJOR=$(sed -E 's/^v?([0-9]+).*/\1/' <<<"$MASTODON_VERSION")
log "Mastodon: $MASTODON_VERSION ($MASTODON_COMMIT), latest stable is $LATEST_MASTODON"

# --- Bird UI --------------------------------------------------------------
if [ -n "$BIRDUI_REF" ]; then
  BIRDUI_COMMIT=$(resolve_commit "$BIRDUI_REPO" "$BIRDUI_REF")
  if [[ "$BIRDUI_REF" =~ ^[0-9a-f]{7,40}$ ]]; then
    BIRDUI_LABEL="${BIRDUI_COMMIT:0:7}"
  else
    BIRDUI_LABEL="$BIRDUI_REF"
  fi
elif [ "$BIRDUI_TRACK" = "main" ]; then
  BIRDUI_COMMIT=$(resolve_commit "$BIRDUI_REPO" main)
  BIRDUI_LABEL="main-${BIRDUI_COMMIT:0:7}"
else
  # Stable Bird UI releases look like 5.0.0-2026-12-02; pre-releases carry
  # alpha/beta/rc and are skipped. Use the newest one for this Mastodon major.
  BIRDUI_REF=$(remote_tags "$BIRDUI_REPO" \
    | grep -E "^${MASTODON_MAJOR}\.[0-9]+\.[0-9]+-[0-9]{4}-[0-9]{2}-[0-9]{2}$" \
    | sort -V | tail -n1 || true)
  [ -n "$BIRDUI_REF" ] || die "No stable Bird UI release for Mastodon ${MASTODON_MAJOR}.x yet; set BIRDUI_TRACK=main or BIRDUI_REF to override"
  BIRDUI_COMMIT=$(resolve_commit "$BIRDUI_REPO" "$BIRDUI_REF")
  BIRDUI_LABEL="$BIRDUI_REF"
fi
log "Bird UI: $BIRDUI_LABEL ($BIRDUI_COMMIT)"

# --- Tags -----------------------------------------------------------------
sanitize() { tr -c 'A-Za-z0-9_.\n-' '-' <<<"$1" | cut -c1-128; }

BUILD_TAG=$(sanitize "${MASTODON_VERSION}-birdui-${BIRDUI_LABEL}")
TAGS="${IMAGE}:${BUILD_TAG},${IMAGE}:${MASTODON_VERSION}"
if [ "$MASTODON_VERSION" = "$LATEST_MASTODON" ]; then
  TAGS="${TAGS},${IMAGE}:latest"
fi
log "Tags: $TAGS"

# --- Already built? -------------------------------------------------------
# Ask the registry for the manifest. Credentials (DOCKERHUB_USERNAME /
# DOCKERHUB_TOKEN) are used when present so private repositories work too.
AUTH=()
if [ -n "${DOCKERHUB_USERNAME:-}" ] && [ -n "${DOCKERHUB_TOKEN:-}" ]; then
  AUTH=(-u "${DOCKERHUB_USERNAME}:${DOCKERHUB_TOKEN}")
fi
TOKEN=$(curl -fsS "${AUTH[@]}" \
  "https://auth.docker.io/token?service=registry.docker.io&scope=repository:${IMAGE}:pull" \
  | sed -n 's/.*"token":"\([^"]*\)".*/\1/p') || die "Docker Hub login failed; check DOCKERHUB_USERNAME / DOCKERHUB_TOKEN"
STATUS=$(curl -s -o /dev/null -w '%{http_code}' -I \
  -H "Authorization: Bearer ${TOKEN}" \
  -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
  "https://registry-1.docker.io/v2/${IMAGE}/manifests/${BUILD_TAG}" || echo 000)

if [ "$FORCE" = "true" ]; then
  BUILD=true;  log "Forced build"
elif [ "$STATUS" = "200" ]; then
  BUILD=false; log "${IMAGE}:${BUILD_TAG} already exists, nothing to do"
elif [ "$STATUS" = "404" ] || [ "$STATUS" = "401" ]; then
  # 401 here means the repository itself does not exist (yet) or is private
  # and no credentials were given: either way there is no such image to reuse.
  BUILD=true;  log "${IMAGE}:${BUILD_TAG} not found (HTTP $STATUS), building"
else
  die "Docker Hub returned HTTP $STATUS checking ${IMAGE}:${BUILD_TAG}; not building blind"
fi

{
  echo "mastodon_version=$MASTODON_VERSION"
  echo "mastodon_commit=$MASTODON_COMMIT"
  echo "birdui_label=$BIRDUI_LABEL"
  echo "birdui_commit=$BIRDUI_COMMIT"
  echo "build_tag=$BUILD_TAG"
  echo "tags=$TAGS"
  echo "build=$BUILD"
} >> "$OUT"
