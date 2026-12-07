# Contributing

Thanks for helping! The most useful contributions to this project are:

- **Printer reports.** Tell us whether the relay works with your printer, using the
  [printer compatibility form](https://github.com/jmoore2333/legacy-printer-airprint-relay/issues/new?template=printer_report.yml).
  Reports fill the [Compatibility-List](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Compatibility-List).
- **Printer profiles** for models you own (see [Printer profiles](#printer-profiles)).
- **Documentation fixes**, especially install notes for platforms marked *Expected*.
- **Bug fixes** with a test that shows the problem.

Questions are welcome in [Discussions](https://github.com/jmoore2333/legacy-printer-airprint-relay/discussions/categories/q-a).
Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Ground rules

- **No personal or network details.** Never commit real IP addresses, host names, serial numbers, user names or
  home-directory paths, in files or in commit messages. Examples use `192.0.2.10` (printer), `192.0.2.20` (relay
  host), `192.0.2.0/24`, `printer.local` and `nas.local`. `make privacy` checks the working tree and the whole
  history (including author e-mails and commit time zones); to also catch strings specific to you, list them one
  per line in `.privacy-denylist` (it is gitignored). To run it automatically before every push, enable the hook
  once per clone: `git config core.hooksPath .githooks`.
- **Commit with your GitHub noreply address** (`<id>+<user>@users.noreply.github.com`, see GitHub's *Settings ›
  Emails*) unless you want your e-mail address in the public history. Commit dates carry your time-zone offset;
  `TZ=UTC git commit …` avoids that.
- **No vendor PPD files.** Most may not be redistributed. The relay renders its own MIT-licensed PostScript PPD,
  and users who need a vendor PPD mount their own copy with `PPD_FILE`. See
  [profiles/README.md](profiles/README.md#never-commit-vendor-ppds).
- **Don't over-claim.** Describe platforms, printers and features with the status words below.

### Status wording: Tested, Expected, Experimental

| Word | Meaning |
| --- | --- |
| **Tested** | Printers and client devices (iPhone, iPad, Mac, Windows, Android): run on real hardware. Software and platform behaviour: exercised by the automated end-to-end suite or on real hardware. |
| **Expected** | Should work by design, but nobody has validated it yet. Reports welcome. |
| **Experimental** | Known caveats, needs extra setup, or not validated. |

"Tested" is not a promise of support: it records what has actually been run. Move something from *Expected* to
*Tested* only with a real report (an issue, or a pull request that says what was run on which hardware).

## Development setup

You need **Docker** (with Compose v2), `make`, `bash` and `git`. Nothing else needs to be installed: every
linter and test runs in a container, except the landing-site check, a bash script that uses only `git` and the
standard text tools (and `python3`, when present, for one extra check).

```sh
git clone https://github.com/jmoore2333/legacy-printer-airprint-relay.git
cd legacy-printer-airprint-relay
make build      # build the image for this machine as legacy-printer-airprint-relay:dev
make e2e        # end-to-end tests against that image (21 tests, about 6 minutes, no printer needed)
make lint       # shellcheck, hadolint, yamllint, actionlint, docker compose config, markdownlint, site check
make privacy    # scan files and the whole git history for personal data
```

Useful variations:

| Command | What it does |
| --- | --- |
| `make help` | List the targets. |
| `PLATFORM=linux/amd64 make build` | Cross-build for amd64 (CI tests amd64; Apple silicon builds arm64 by default). |
| `make build-multiarch` | Build linux/amd64 and linux/arm64 with buildx, without pushing. |
| `TESTS="boot mdns" make e2e` | Run selected tests (names are listed at the end of `tests/e2e/run.sh`). |
| `E2E_PROFILE=generic-postscript make e2e` | Run the suite against another built-in profile. |
| `KEEP=1 make e2e` | Leave the test stack running afterwards for inspection. |
| `make site-check` | Check the landing site under `site/` (also part of `make lint`). |
| `make site-preview` | Serve the landing site at `http://localhost:8788`. The one target that needs Node.js. |
| `make clean` | Remove the test stack and the dev image. |

The end-to-end suite starts the relay, a client and a fake JetDirect printer on a private Docker network. It covers
configuration errors, IPP capabilities, the health check, admin access over plain HTTP, a client on a second Docker
network being refused, real multicast mDNS between containers, PPD linting, jobs held while the printer is off,
container re-creation and a hard kill during an outage and more. It does not need host networking or a printer, and
it runs the relay with the same reduced Linux capabilities as the published compose files.

CI also checks links. To run the same check locally:

```sh
docker run --rm -v "$PWD:/input:ro" -w /input lycheeverse/lychee:0.24.2 \
  --config lychee.toml --offline './**/*.md' site/public/llms.txt
```

## Project layout

| Path | Contents |
| --- | --- |
| `image/Dockerfile` | The container image. The build context is the repository root. |
| `image/rootfs/usr/local/bin/lpar-*` | Entrypoint, queue provisioning, PPD rendering, self-check, AirPrint advertisement, healthcheck, `lpar-status`. |
| `image/rootfs/usr/local/lib/lpar/common.sh` | Shared POSIX shell helpers (logging, validation, paper table). |
| `image/rootfs/usr/local/share/lpar/` | PPD template and the `ipptool` tests used at runtime. |
| `profiles/` | Built-in printer profiles, baked into the image. |
| `compose.yaml`, `.env.example` | What users deploy. |
| `examples/` | Platform-specific compose files and notes. |
| `tests/e2e/` | End-to-end suite (`run.sh`, `compose.test.yaml`). |
| `tests/ipp/`, `tests/fixtures/` | `ipptool` tests and print jobs used by the suite. |
| `scripts/` | Privacy check, landing-site check, `profile-from-ppd.sh`, macOS client helper. |
| `docs/wiki/` | Source of the GitHub wiki (published by CI). |
| `site/` | The landing page at `legacyprinters.moore.nyc`: static files, deployed by the maintainer. |
| `.github/` | Workflows, issue forms, Dependabot. |

## Making changes

### Shell scripts

- Scripts in the image are POSIX `sh` (Debian's `dash`); helper scripts in `scripts/` may use `bash`.
- They must pass `make shellcheck`. Use `set -eu` (or `set -euo pipefail` in bash) and two-space indentation.
- Log through `log`, `warn` and `die` from `common.sh`, so messages start with `[lpar]`.
- Never enable `set -x` in the entrypoint, and never print secrets: the admin password passes through it.
- Start new files with an `# SPDX-License-Identifier: MIT` line.

### Environment variables

The relay is configured only through environment variables, and five places must agree. When you add, rename or
change the default of a variable, update all of them in the same pull request:

1. `image/rootfs/usr/local/bin/lpar-entrypoint` (default and validation)
2. `compose.yaml` (passed through as `VAR: ${VAR:-}` so an unset value stays empty)
3. `examples/*/compose.yaml` (`synology-portainer`, `raspberry-pi` and `macvlan`, which list every variable too)
4. `.env.example` (with a short comment)
5. `docs/wiki/Configuration-Reference.md`

Invalid values must stop the container with a clear `[lpar] ERROR: …` message rather than be silently ignored, and
the `config_validation` test in `tests/e2e/run.sh` should cover them.

### Printer profiles

A profile is a short `profiles/<manufacturer>-<model>.env` file with the model's name, PostScript level,
resolution, colour and duplex. The file format, rules and checklist are in
[profiles/README.md](profiles/README.md). The full guide, including testing on a real printer, is on the wiki:
[Create-a-Printer-Profile](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Create-a-Printer-Profile)
(and [Agent-Guide-Printer-Profile](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Agent-Guide-Printer-Profile)
if you work with an AI coding agent).

A profile that has not been tried on the actual printer is fine to contribute; its Compatibility-List entry then
says **Expected**.

### Documentation

- All documentation lives in `docs/wiki/` and is published to the
  [wiki](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki) by `.github/workflows/wiki.yml` when it
  changes on `main`. Edit the files here, not the wiki in the browser: the wiki is overwritten on every publish.
- Inside the wiki, link to other pages GitHub-style without the extension: `[Quick start](Quick-Start)`. Link to
  repository files with full URLs (`https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/<path>`).
  From the README, link to wiki pages with full wiki URLs.
- Add new pages to `docs/wiki/_Sidebar.md`.
- Use the status words above, `192.0.2.x` example addresses, and copy-pasteable commands.

### Website

- The landing page at [legacyprinters.moore.nyc](https://legacyprinters.moore.nyc/) lives in `site/public/` as
  plain files: one HTML page, one stylesheet, a Markdown twin (`index.md`), `llms.txt`, `robots.txt` and
  `sitemap.xml`. There is no build step and no Worker script, and it must stay that way. The rules and the deploy
  steps are in [site/README.md](site/README.md).
- It repeats what the README and the wiki say, so change those first. `make site-check` fails if a link points at
  a page that does not exist, if the quick-start commands differ from the README's, or if a version number
  appears.
- The repository ships no JavaScript for the site. Visits are counted with Cloudflare Web Analytics, whose beacon
  Cloudflare adds at the edge; the Content-Security-Policy allows that one script, and `make site-check` fails if
  the policy changes.
- Commits that touch only `site/` use `docs:` or `chore:`; release-please ignores the folder.

## Commits and pull requests

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/), because
[release-please](https://github.com/googleapis/release-please) builds the version number and changelog from them.

| Type | Use for | Effect on the next release |
| --- | --- | --- |
| `feat:` | A new user-visible capability (a variable, a profile, a platform) | Minor version, listed under Features |
| `fix:` | A bug fix | Patch version, listed under Bug Fixes |
| `perf:`, `revert:` | Performance improvements, reverts | Patch version, listed |
| `docs:`, `test:`, `ci:`, `build:`, `refactor:`, `chore:` | Everything else | No release on their own, not listed |

Add `!` after the type (`feat!: …`) or a `BREAKING CHANGE:` footer for changes that require users to change their
configuration. While the version is 0.x that bumps the minor version (`bump-minor-pre-major` in
`release-please-config.json`); from 1.0.0 on it bumps the major version. A scope is optional: `fix(avahi): …`,
`feat(profiles): …`.

Pull requests are squash-merged, so the **pull request title** becomes the commit message on `main`: make it a
Conventional Commit (the *PR title* check enforces this). Before opening one, run:

```sh
make lint && make build && make e2e && make privacy
```

No CLA or DCO sign-off is required. By contributing you agree that your contribution is licensed under the
[MIT licence](LICENSE) of this repository.

## How releases work

1. Every push to `main` runs release-please (`.github/workflows/release.yml`). It keeps a release pull request
   open, titled like `chore(main): release 0.2.0`, with the next version number and the changelog entry.
2. The maintainer checks the release against the
   [Maintainers-Release-Gate](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Maintainers-Release-Gate),
   approves the pull request's workflow runs (GitHub holds them until then, see below) and merges it once they are
   green.
3. release-please tags `vX.Y.Z` and creates the GitHub release. The same workflow run builds the image, runs the
   end-to-end suite against it and pushes `ghcr.io/jmoore2333/legacy-printer-airprint-relay` for linux/amd64 and
   linux/arm64, tagged `X.Y.Z`, `X.Y`, `X` (from 1.0.0 on) and `latest`, with an SBOM and build provenance. If that
   publish fails or never runs, *Actions › Publish release image* (`.github/workflows/publish-release.yml`)
   publishes the existing tag; an existing `X.Y.Z` image is never overwritten.
4. Every Monday, `.github/workflows/rebuild.yml` rebuilds the latest release with current Debian packages, runs
   the suite again, moves `X.Y`, `X` and `latest`, and adds a dated tag `X.Y.Z-rYYYYMMDD`. The `X.Y.Z` tag itself
   is never changed. GitHub pauses scheduled workflows after 60 days without repository activity; the maintainer
   re-enables it when GitHub's e-mail arrives.

So for users: `latest` (and `X`, from 1.0.0 on) receives the security rebuilds. `X.Y` is rebuilt only while it is
the newest release line; once X.(Y+1).0 is out it no longer changes. `X.Y.Z` never changes, and `X.Y.Z-rYYYYMMDD`
pins one specific rebuild.

The first release is `0.1.0` (`initial-version` in `release-please-config.json`), and 0.x releases follow until the
maintainer cuts 1.0.0 deliberately with a `Release-As: 1.0.0` footer (see
[Maintainers-Release-Gate](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Maintainers-Release-Gate)).
Because pull requests are squash-merged with the title as the message, such a footer must be typed into the
squash-merge dialog's extended description; check the version in the release pull request's title before merging
it. CI does not start by itself on the release pull request: it is opened with the workflow's own token, so GitHub
creates the runs but holds them until a maintainer selects **Approve workflows to run**. The pull request only
changes `CHANGELOG.md` and `.release-please-manifest.json`.

## Dependency updates

- **Actions.** Every workflow pins its actions to a commit. Dependabot checks them on Mondays
  (`.github/dependabot.yml`), waits seven days after an action's new release, and opens pull requests with the
  `ci` prefix, which never cause a release. Two kinds merge by themselves once the required checks pass
  (`.github/workflows/dependabot-automerge.yml` turns on auto-merge for them): the pull request with all minor and
  patch updates, and the one with major updates of the actions that pull-request CI runs. A major update of an
  action that runs only on `main` or when an image is published (`docker/login-action`, `docker/metadata-action`,
  `actions/attest-build-provenance`, `googleapis/release-please-action`) waits for the maintainer, because no pull
  request can test it. A Dependabot pull request that stays open therefore needs a look: it is one of those
  majors, a required check failed, it conflicts with `main`, or the auto-merge job failed. When a workflow starts
  to use a new action that pull-request CI runs, add it to the `ci-majors` group in `.github/dependabot.yml`.
- **Debian base image and packages.** These are not Dependabot's: every published image re-resolves the base
  image and upgrades its packages, and the Monday rebuild above refreshes the latest release.
- **Linter images** pinned in the `Makefile` are updated by hand.

## Maintainer-only tasks

Changing the repository's visibility, publishing or deleting packages, editing repository settings, merging
release pull requests and deploying the website are done by the maintainer only. One-time settings the workflows rely on:

- Settings › General › Pull Requests: allow squash merging, with the pull request title as the default commit
  message. Allow auto-merge, so that Dependabot's routine pull requests can merge themselves.
- A branch ruleset on `main` that requires the CI checks and *PR title*. Release pull requests need no bypass:
  their runs start when a maintainer approves them (see the release gate).
- Settings › Actions › General: allow GitHub Actions to create and approve pull requests (release-please).
- In the repository's security settings: enable private vulnerability reporting (see [SECURITY.md](SECURITY.md)).
- Discussions enabled, with the default Q&A category (linked from the issue forms).
- Wiki: create any page once (the wiki's git repository exists only after that), then run the Wiki workflow.
- The image package inherits the repository's visibility, so it is public; after the first release, check that
  an anonymous `docker pull` works.
