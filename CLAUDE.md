# CLAUDE.md

Conventions for AI coding agents working in this repository. Human contributors: see
[CONTRIBUTING.md](CONTRIBUTING.md), which has the details behind these rules.

## What this is

legacy-printer-airprint-relay: a CUPS + Avahi container (Debian trixie-slim, linux/amd64 + linux/arm64) that makes an
old network printer (socket/JetDirect, LPD or IPP; PostScript or PCL) appear as an AirPrint-compatible printer.
It is configured only through environment variables, re-applied at every container start.

- `image/rootfs/usr/local/bin/lpar-*`: entrypoint, provisioning, self-check, AirPrint advertisement (POSIX sh)
- `profiles/*.env`: printer profiles (model keys only; format in `profiles/README.md`)
- `tests/e2e/run.sh`: end-to-end suite; `docs/wiki/`: all documentation; `.github/`: CI, release, issue forms
- `site/`: landing page for `legacyprinters.moore.nyc` (static files; rules in `site/README.md`)

## Rules

- **Publishing is maintainer-only.** Never change repository visibility, push, tag, create releases, publish or
  delete packages, edit repository settings, publish the wiki, or merge release pull requests. Prepare changes
  locally and say what the maintainer needs to do.
- **No personal or LAN data.** No real IP addresses, host names, serial numbers, home-directory paths or e-mail
  addresses (the only public address is `j@moore.nyc`). Examples use `192.0.2.10` (printer), `192.0.2.20` (relay
  host), `192.0.2.0/24`, `printer.local`, `nas.local`. This applies to commit messages too.
- **No vendor PPDs.** Never add `*.ppd` / `*.ppd.gz` files or paste their contents; most are not redistributable.
  Read them from outside the clone only (`scripts/profile-from-ppd.sh` reads, never copies).
- **Tested is not supported.** Use the status words exactly: **Tested** = printers and client devices: run on real
  hardware; software/platform behaviour: the e2e suite or real hardware; **Expected** = should work by design,
  not validated; **Experimental** = caveats, extra setup, or not validated. Never upgrade a status without a
  real test report, and never claim official support or affiliation (AirPrint and Apple, Xerox, Synology:
  trademarks, no affiliation).
- **Environment-variable parity.** A new, renamed or re-defaulted variable must be changed in all five places in
  the same commit: `image/rootfs/usr/local/bin/lpar-entrypoint`, `compose.yaml`, `examples/*/compose.yaml`
  (synology-portainer, raspberry-pi, macvlan), `.env.example`, `docs/wiki/Configuration-Reference.md`. Invalid
  values must fail fast with `[lpar] ERROR: …`.
- **Docs live in `docs/wiki/`.** Wiki pages link to each other as `[Text](Page-Name)` (no `.md`); README links
  use full `https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/<Page-Name>` URLs. Page names are
  fixed; add new pages to `_Sidebar.md`. CI publishes the wiki; never edit it in the browser.
- **Website.** `site/` is static assets only: never add a Worker script (`main`), bindings, a build step,
  JavaScript, inline styles, third-party requests, e-mail addresses or version numbers. One exception, decided by
  the maintainer: visits are counted with Cloudflare Web Analytics. Cloudflare adds its beacon at the edge, and
  the Content-Security-Policy in `site/public/_headers` allows that script and nothing else
  (`scripts/site-check.sh` pins the policy). The site repeats the README and wiki, so change those first and keep
  `index.html`, `index.md` and `llms.txt` in step. Deploying (`wrangler deploy`, or any Wrangler command that
  uploads) publishes to the maintainer's Cloudflare account, on the live custom domain: only when the maintainer
  asks for that deploy, and never change zone settings. Commits touching only `site/` are `docs:` or `chore:`.
- **Generated files.** Do not edit `CHANGELOG.md` or `.release-please-manifest.json` by hand; release-please owns
  them.
- **Shell.** Image scripts are POSIX sh and shellcheck-clean; log through `log`/`warn`/`die` in `common.sh`; never
  `set -x` in the entrypoint or print secrets (the admin password passes through it).
- **Workflows.** Pin third-party actions to a full commit SHA with a `# vX.Y.Z` comment; top-level
  `permissions: contents: read`, elevated per job only where needed; never `pull_request_target`.

## Before committing

Everything runs in Docker (the site check is a plain bash script); nothing else needs installing.

```sh
make lint      # shellcheck, hadolint, yamllint, actionlint, compose config, markdownlint, site check
make build     # image as legacy-printer-airprint-relay:dev
make e2e       # 21 tests, about 6 minutes; TESTS="boot mdns" to run a subset
make privacy   # personal data in files and history (incl. commit e-mails and time zones); must print "clean"
```

Commit messages and PR titles are [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`,
`docs:`, `test:`, `ci:`, `build:`, `refactor:`, `chore:`; `!` for breaking changes): release-please derives
versions and the changelog from them.
