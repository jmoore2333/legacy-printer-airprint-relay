# Security policy

## Supported versions

| Version | Security fixes |
| --- | --- |
| Latest minor release (the `latest` image tag, and `X.Y` while it is the newest release line) | Yes |
| Older releases | No, please upgrade |

The `latest` tag (and `X`, from 1.0.0 on) is rebuilt every week with current Debian packages (while the repository
is active; GitHub pauses scheduled workflows after 60 days without activity), so most security fixes in the bundled
software (CUPS, Ghostscript, Avahi and so on) reach you without a new release. `X.Y` is rebuilt only while it is the
newest release line; after X.(Y+1).0 is released it no longer changes. A fixed `X.Y.Z` tag never changes and
therefore does not receive these rebuilds. See [How releases work](CONTRIBUTING.md#how-releases-work).

## Reporting a vulnerability

Please **do not open a public issue** for security problems. Report them privately through GitHub's
[Report a vulnerability](https://github.com/jmoore2333/legacy-printer-airprint-relay/security/advisories/new) form
(Security tab › Advisories). If you cannot use GitHub, e-mail [j@moore.nyc](mailto:j@moore.nyc).

Helpful details:

- the image tag (or commit) and host platform;
- your configuration, with passwords and addresses removed;
- steps to reproduce, and what an attacker gains.

## What to expect

This is a hobby project maintained in spare time, so handling is best-effort. The aim is to:

- acknowledge your report within about a week;
- agree with you on a fix and a disclosure date;
- ship the fix as a patch release and publish a GitHub security advisory once a fixed image is available;
- credit you in the advisory, unless you prefer not to be named.

## Scope

The relay is meant for a trusted home or small-office LAN. It makes one network printer available to AirPrint
clients on that LAN.

### In scope

- The container image built from this repository: the `lpar-*` scripts, the CUPS and Avahi configuration they
  generate, and the defaults.
- For example: printing or administration from addresses the documentation says are refused; administration
  without the configured password, or any remote change to the queue while remote administration is off; passwords
  or credentials from `PRINTER_URI` appearing in logs, `lpar-status` output or image layers.
- The build and release workflows, for example a way to get untrusted code into a published image.
- Configuration in this image that makes a known upstream vulnerability reachable when it otherwise would not be.

### Out of scope

- Exposing the relay to the internet (port forwarding of 631, reverse proxies), which the documentation says not
  to do.
- Vulnerabilities in the upstream software itself: CUPS and cups-filters (OpenPrinting), Ghostscript (Artifex),
  Avahi, D-Bus or Debian. Please report those upstream or to the
  [Debian security team](https://www.debian.org/security/). Do tell us if one is exploitable in this image's default
  configuration and the latest image does not yet contain Debian's fix.
- Attacks that require control of the host, the Docker daemon, or the container's environment variables and
  volumes. Whoever sets those already controls the relay.
- Properties of the LAN protocols involved, which are unauthenticated by design: anyone on an allowed subnet can
  print, anyone on the LAN can advertise a printer over mDNS, and the relay talks to the printer over raw socket,
  LPD or IPP without encryption.
- Denial of service by sending many print jobs from the LAN.

## Security design in brief

- **LAN only.** Printing is allowed from localhost, the subnets of the host's LAN interface (not from other Docker
  networks on the host) and any `ALLOWED_NETWORKS`. Never forward port 631 or publish it through a reverse proxy;
  if your hosts have global IPv6 addresses, firewall 631.
- **Remote administration is off by default.** It is enabled only when `CUPS_ADMIN_PASSWORD` (or
  `CUPS_ADMIN_PASSWORD_FILE`) is set, and then only over HTTPS: credentials are never accepted over plain HTTP.
  The configuration comes from environment variables and is re-rendered at every start, so leaving administration
  off loses nothing.
- **Small attack surface.** `cups-browsed` is not installed, so the 2024 cups-browsed remote-code-execution chain
  does not apply.
- **Root inside the container, few capabilities.** `cupsd` needs root to bind port 631 and switches to the `lp`
  user for print filters. The container uses host networking, which AirPrint discovery requires; the compose files
  drop all Linux capabilities except the few the relay needs (no `NET_RAW`) and set `no-new-privileges`.
- **Supply chain.** Every change is scanned with [Grype](https://github.com/anchore/grype) in CI, which fails on
  critical vulnerabilities that already have a fix. Published images start from the current Debian base, are rebuilt
  weekly, tested and scanned again before they are pushed, and carry an SBOM and build provenance. Workflow actions
  are pinned to commit SHAs.

More detail: the [Security](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Security) wiki page.
