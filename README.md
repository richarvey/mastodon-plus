# Mastodon with Bird UI

Ready-to-run Docker images of [Mastodon](https://github.com/mastodon/mastodon)
with [Mastodon Bird UI](https://github.com/rollecode/mastodon-bird-ui) built in
as a site theme. Bird UI is by [@rolle](https://mementomori.social/@rolle) (be
sure to give them a follow) and gives Mastodon a clean, familiar,
Twitter-style layout on desktop and mobile.

![Mastodon Bird UI on desktop and mobile, the desktop view split between dark and light mode](img/hero.png)

<sub>Screenshot from [rollecode/mastodon-bird-ui](https://github.com/rollecode/mastodon-bird-ui), MIT licensed.</sub>

- **Drop-in replacement** for the official `ghcr.io/mastodon/mastodon` image
- **Multi-arch**: `linux/amd64` and `linux/arm64`, both built natively
- **Always current**: new Mastodon and Bird UI releases are built automatically

## Quick start

```bash
docker pull richarvey/mastodon-bird-ui:latest
```

### Tags

| Tag | What you get |
|-----|--------------|
| `latest` | The newest Mastodon release with the newest Bird UI release |
| `v5.0.0` | That Mastodon version, rebuilt whenever Bird UI has a new release |
| `v5.0.0-birdui-5.0.0-2026-12-02` | One exact Mastodon + Bird UI pair. Never changes, so it's the safest tag to pin in production |

Every tag is multi-arch: Docker pulls the right architecture automatically.

## What's in the image

The image is Mastodon's own Dockerfile, built from the upstream release
source. The only change is what rolle's
[`install-to-mastodon.sh`](https://github.com/rollecode/mastodon-bird-ui/blob/main/scripts/install-to-mastodon.sh)
does: add the Bird UI styles, register them in `config/themes.yml`, and name
them in the English and Finnish locales. The build also gives every other
language that names its themes the English Bird UI names, so no language
shows two themes both called "Mastodon".

Changes to Mastodon itself are kept as patch files in [`patches/`](patches/)
and applied to every version built. If one no longer fits a new Mastodon
release, the build stops rather than publishing without it. Currently there
is one: the post character limit can be set in `.env.production` (see
[Post character limit](#post-character-limit)). Left unset, it stays at
Mastodon's 500.

Your users choose a theme in **Preferences > Appearance**:

| Theme | Notes |
|-------|-------|
| **Mastodon Bird UI** | The server default. Follows each user's light or dark mode |
| Mastodon Bird UI (Ultra accessible) | Built for people with serious vision impairment |
| Mastodon Bird UI (Ultra accessible Plus+) | As above, with even larger text |
| Mastodon | Stock Mastodon, for anyone who prefers it |

## Running it

### Docker Compose

Start from the `docker-compose.yml` in the
[Mastodon release](https://github.com/mastodon/mastodon/releases) you are
running and change the image of the **`web`** and **`sidekiq`** services:

```yaml
services:
  web:
    image: richarvey/mastodon-bird-ui:v5.0.0
    # ...rest unchanged

  sidekiq:
    image: richarvey/mastodon-bird-ui:v5.0.0
    # ...rest unchanged

  streaming:
    # Bird UI does not touch the streaming server: keep the upstream image
    image: ghcr.io/mastodon/mastodon-streaming:v5.0.0
```

Keep `web`, `sidekiq` and `streaming` on the same Mastodon version.

### Switching from the official image

The image is a like-for-like swap: same paths, user, ports and commands, so
your `.env.production` and volumes need no changes. Follow the
[Mastodon release notes](https://github.com/mastodon/mastodon/releases) for
each upgrade as usual, including any database migrations:

```bash
docker compose run --rm web bundle exec rails db:migrate
```

### Post character limit

Mastodon's 500-character limit is hardcoded upstream. In this image it is read
from `MAX_TOOT_CHARS` when Mastodon starts (the same name glitch-soc uses):

```bash
# .env.production
MAX_TOOT_CHARS=1000
```

Then recreate `web` and `sidekiq` so they pick it up; no rebuild needed:

```bash
docker compose up -d --force-recreate web sidekiq
```

The new limit is enforced straight away. The web UI's counter and apps read it
from the server's instance info, which Mastodon caches for a few minutes, so
they can show the old limit briefly. To update it immediately, clear
Mastodon's cache (this leaves Sidekiq's queues alone), then reload the page:

```bash
docker compose run --rm web bin/tootctl cache clear
``` Leave it unset (or set something invalid) for 500. The limit
applies to your users' posts; other servers show long posts in full.

### Requirements

Bird UI 5 needs **Mastodon 5.0 or newer**, so images are built for Mastodon
5.x onwards. Images for Mastodon 4.x came from the previous manual build
process and are not rebuilt.

## How the images are built

Builds run in Forgejo Actions on
[code.squarecows.com](https://code.squarecows.com/ric/docker-mastodon-bird-ui)
([`.forgejo/workflows/build.yml`](.forgejo/workflows/build.yml)):

```
 every 3 hours ──► check upstream ──► already on Docker Hub? ──► yes: stop
                                                │
                                                no
                                                ▼
                        build amd64 (native) ║ build arm64 (native)
                                                ▼
                          merge into one multi-arch image, push tags
```

1. **Check upstream** ([`scripts/resolve-versions.sh`](scripts/resolve-versions.sh)).
   Find the newest stable Mastodon release (`vX.Y.Z`, no release candidates)
   and the newest stable Bird UI release for that Mastodon major version.
   If the `<mastodon>-birdui-<birdui>` tag is already on Docker Hub, there is
   nothing to do.
2. **Build** ([`scripts/prepare-source.sh`](scripts/prepare-source.sh)). On an
   amd64 runner and an arm64 runner at once: fetch both projects at the exact
   commits found in step 1, run rolle's install script, apply `patches/`, and
   build Mastodon's Dockerfile. There is no emulation. Each image is pushed untagged (by
   digest), and the layer cache is kept on each runner, so a Bird UI-only
   update rebuilds quickly.
3. **Publish**. Join the two digests into one multi-arch image and push the
   tags.

### When it runs

- **On a schedule**, every 3 hours. A new Mastodon *or* Bird UI release
  produces a tag that does not exist yet, so it gets built. Otherwise the run
  stops after the version check.
- **On push to `main`** when the workflow, scripts or patches change. This always
  rebuilds, because the change affects what goes into the image.
- **By hand**: *Actions > Build Mastodon Bird UI > Run workflow*. You can pick
  a Mastodon tag, a Bird UI tag/branch/commit, and force a rebuild of
  something already published.

### Configuration

Set in the repository's **Settings > Actions**:

| Type | Name | Purpose |
|------|------|---------|
| Secret | `DOCKERHUB_TOKEN` | Docker Hub access token with Read & Write |
| Variable | `DOCKERHUB_USERNAME` | Docker Hub user, e.g. `richarvey` |
| Variable | `DOCKERHUB_IMAGE` | Optional. Image to push. Default `richarvey/mastodon-bird-ui` |
| Variable | `BIRDUI_TRACK` | Optional. `release` (default), or `main` to rebuild on every Bird UI commit |
| Variable | `BIRDUI_OPTIONS` | Optional. Flags for rolle's install script. Default `--default --variations`; use `--variations` to keep stock Mastodon as the default theme |

The workflow runs on runners labelled `linux` + `amd64` and `linux` + `arm64`
that execute jobs on the host, with Docker and buildx installed. Build cache is
kept in `/var/tmp/mastodon-bird-ui-buildcache` on each runner.

## Building it yourself

You need `git`, `curl`, and Docker with buildx.

```bash
git clone https://code.squarecows.com/ric/docker-mastodon-bird-ui.git
cd docker-mastodon-bird-ui

# Newest Mastodon + Bird UI, for this machine's architecture
./build.sh

# Both architectures, pushed to your own repository (docker login first;
# the architecture that isn't native is emulated with QEMU, which is slow)
PUSH=true IMAGE=you/mastodon-bird-ui ./build.sh
```

`build.sh` takes the same settings as the workflow as environment variables,
e.g. `MASTODON_VERSION=v5.0.0` or `BIRDUI_REF=main`.

If you only want the patched source tree, to build it some other way:

```bash
scripts/prepare-source.sh v5.0.0 5.0.0-2026-12-02 build
# patched source is now in build/mastodon
```

## Translations

rolle's install script names the themes in English and Finnish. Every other
language uses the English names. To translate them, contribute upstream to
[mastodon-bird-ui](https://github.com/rollecode/mastodon-bird-ui) so every
Bird UI install benefits.

## Credits

- [Mastodon](https://github.com/mastodon/mastodon), AGPL-3.0
- [Mastodon Bird UI](https://github.com/rollecode/mastodon-bird-ui) by Roni
  Laukkarinen ([@rolle](https://mementomori.social/@rolle)), MIT. If you
  enjoy it, consider [sponsoring rolle](https://github.com/sponsors/ronilaukkarinen).
