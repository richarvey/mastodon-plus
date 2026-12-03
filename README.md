# docker-mastodon-bird-ui

Docker images of [Mastodon](https://github.com/mastodon/mastodon) with the
**Mastodon Bird UI** theme by [@rolle](https://mementomori.social/@rolle)
(be sure to give them a follow) built in as a site theme. Bird UI makes
Mastodon feel like the good old days of Twitter. Theme details:
[rollecode/mastodon-bird-ui](https://github.com/rollecode/mastodon-bird-ui).

The image is the official Mastodon image, built from the upstream release
source with nothing changed except what rolle's own
[`install-to-mastodon.sh`](https://github.com/rollecode/mastodon-bird-ui/blob/main/scripts/install-to-mastodon.sh)
does: add the theme files, register the themes in `config/themes.yml`, and
name them in the English and Finnish locales.

![The Bird UI Theme](./img/full.png)

## Using the image

```bash
docker pull richarvey/mastodon-bird-ui:latest
```

Images are multi-arch (`linux/amd64` and `linux/arm64`).

| Tag | Meaning |
|-----|---------|
| `latest` | Newest Mastodon release with the newest Bird UI release |
| `v5.0.0` | That Mastodon release with the newest Bird UI built for it |
| `v5.0.0-birdui-5.0.0-2026-12-02` | Exact pair, never changes. Also how the scheduled check knows this pair is already built |
| `…-amd64`, `…-arm64` | Single-arch build intermediates, used to make the above |

Bird UI is the server's **default theme**, and its Ultra accessible variants
are offered too. Stock Mastodon stays available as "Mastodon" in
Preferences > Appearance.

![Screenshot of the preferences/appearances screen](./img/preferences.png)

### Docker Compose

Take the `docker-compose.yml` from the
[Mastodon release](https://github.com/mastodon/mastodon/releases) you run and
change the image of the **`web`** and **`sidekiq`** services only:

```yaml
  web:
    image: richarvey/mastodon-bird-ui:v5.0.0
    # ...
  sidekiq:
    image: richarvey/mastodon-bird-ui:v5.0.0
    # ...
  streaming:
    # Bird UI does not touch the streaming server: keep the upstream image
    image: ghcr.io/mastodon/mastodon-streaming:v5.0.0
```

Keep the Mastodon version of `web`, `sidekiq` and `streaming` the same.

## How the images are built

Everything runs in Forgejo Actions:
[`.forgejo/workflows/build.yml`](.forgejo/workflows/build.yml).

1. **Check upstream** ([`scripts/resolve-versions.sh`](scripts/resolve-versions.sh)):
   finds the newest stable Mastodon release (`vX.Y.Z` tag, no rc/beta) and the
   newest stable Bird UI release for that Mastodon major version
   (e.g. `5.0.0-2026-12-02`), then asks Docker Hub whether
   `v<mastodon>-birdui-<birdui>` already exists. If it does, the run stops.
2. **Build** ([`scripts/prepare-source.sh`](scripts/prepare-source.sh)): on a
   native amd64 runner and a native arm64 runner at the same time, fetch both
   sources at the resolved commits, run rolle's install script, and build
   Mastodon's own Dockerfile. Each pushes a `-amd64` or `-arm64` tag.
3. **Publish**: merge the two into one multi-arch image and push all the tags.

### When it runs

* **Every 3 hours** on a schedule. A new Mastodon release or a new Bird UI
  release gives a tag that is not on Docker Hub yet, so it gets built. No new
  release means the run ends after the version check.
* **On push to `main`** when the workflow or scripts change.
* **By hand**: Actions > *Build Mastodon Bird UI* > *Run workflow*. Here you
  can choose a Mastodon tag, a Bird UI tag/branch/commit, and force a rebuild
  of something already published.

### Settings

In the repository's *Settings > Actions*:

| Kind | Name | Value |
|------|------|-------|
| Secret | `DOCKERHUB_TOKEN` | Docker Hub access token with Read & Write |
| Variable | `DOCKERHUB_USERNAME` | Docker Hub user, e.g. `richarvey` |
| Variable | `DOCKERHUB_IMAGE` | Optional. Default `richarvey/mastodon-bird-ui` |
| Variable | `BIRDUI_TRACK` | Optional. `release` (default) or `main` to rebuild on every Bird UI commit |
| Variable | `BIRDUI_OPTIONS` | Optional. Flags for `install-to-mastodon.sh`. Default `--default --variations`. Set to `--variations` to keep stock Mastodon as the default theme |

The workflow expects runners labelled `linux` + `amd64` and `linux` + `arm64`
that run jobs on the host, with Docker (and buildx) installed.

## Building it yourself

You need git, curl, and Docker with buildx.

```bash
./build.sh                # build newest Mastodon + Bird UI for this machine
PUSH=true IMAGE=you/mastodon-bird-ui ./build.sh   # multi-arch, push to your repo
```

To get just the patched source tree, for example to build it some other way:

```bash
scripts/prepare-source.sh v5.0.0 5.0.0-2026-12-02 build
# result: build/mastodon
```

## Translations

The theme names come from rolle's install script, which names them in English
and Finnish. For other languages, contribute upstream to
[mastodon-bird-ui](https://github.com/rollecode/mastodon-bird-ui), so every
Bird UI install benefits.
