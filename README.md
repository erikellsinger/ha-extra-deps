# ha-extra-deps

A derived [Home Assistant](https://github.com/home-assistant/core) image with Python
dependencies baked in at build time, so Home Assistant can run as a non-root user
with HACS integrations that declare pip requirements.

Built to run [LocalThings](https://github.com/mbillow/localthings) for a Samsung
POWERBOT 9500 (`POWERBOT_9500_19P`) robot vacuum, replacing the cloud SmartThings
integration after Samsung moved its API behind a paid plan that is not sold in
Sweden. LocalThings talks to the vacuum over the LAN instead.

## Why

The official image installs integration requirements at runtime with `uv` into the
system Python site-packages, which only root can write to. Running the container
with a compose `user:` directive makes any integration with pip requirements fail
with `RequirementsNotFound` / `Permission denied`.

Baking the dependencies into the image avoids this entirely: Home Assistant checks
whether each requirement is already installed and skips the runtime install when
the version satisfies the manifest specifier. The container stays rootless, with no
entrypoint wrappers, venvs, or mounted run scripts.

## How it works

- `Dockerfile` starts `FROM ghcr.io/home-assistant/home-assistant:stable` and
  installs `python-deps.txt` with `uv`. The base image sets
  `UV_SYSTEM_PYTHON=true`, so packages land in the system Python.
- `.github/workflows/build.yml` runs an hourly check that compares the current
  base image digest and the latest PyPI version of each dependency against
  `build-state.json`.
- On change (or on push to `Dockerfile`, `python-deps.txt` or the workflow, or via
  manual dispatch), the build job:
  1. Builds a test image (`linux/amd64` only).
  2. Smoke-tests the imports running as UID/GID `3005:3006` with
     `no-new-privileges` and `cap_drop ALL`.
  3. Builds and pushes `stable` and `latest` to GHCR with SBOM and provenance
     attestations.
  4. Commits the new base digest and dependency versions to `build-state.json`
     with `[skip ci]`.

Because the base image digest is tracked, a Home Assistant release (including
Python version bumps) automatically triggers a rebuild, and compiled dependencies
like `cryptography` and `cbor2` are always built against the image's current
Python.

## Usage

```yaml
services:
  ha01:
    image: ghcr.io/erikellsinger/ha-extra-deps\:stable
    pull_policy: always
    user: '3005:3006'
```

The rest of the deployment stays as it is. No entrypoint overrides needed.

- `stable` is the rolling tag, rebuilt whenever Home Assistant `stable` or any
  dependency changes. `latest` is an alias.
- Updates: Watchtower on the rolling tag, or
  `docker compose pull ha01 && docker compose up -d ha01`.
- Verify the baked dependencies are importable as the non-root user:

  ```bash
  docker exec ha01 python3 -c "import smartthings_local; print('deps ok')"
  ```

## Adding dependencies

Add one requirement per line to `python-deps.txt` and push. Use version floors
(`>=`) matching the integration's manifest. The check job tracks each listed
package on <a href="https://pypi.org" target="_blank" rel="noopener">PyPI</a> and
rebuilds when a new version appears.

HACS integrations update independently of this image. If an integration raises
its requirement floor above the baked version, Home Assistant falls back to a
runtime install, which fails on a rootless container. Trigger the workflow
manually (Actions → Run workflow) to rebuild against the latest PyPI versions,
then pull the new image. The hourly check normally keeps the baked versions
current, so this window is small.

## Files

- `Dockerfile` — image definition
- `python-deps.txt` — dependencies baked into the image
- `build-state.json` — last built base digest and dependency versions, written by
  the workflow and read by the check job
- `.github/workflows/build.yml` — check and build pipeline
