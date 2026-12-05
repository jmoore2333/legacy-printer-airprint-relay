# Third-party notices

## This repository

Everything in this repository (scripts, configuration templates, the generic PostScript PPD template, tests and
documentation) is original work released under the [MIT licence](LICENSE), copyright Jeremy Moore, with these
exceptions:

- `CODE_OF_CONDUCT.md` is the [Contributor Covenant](https://www.contributor-covenant.org) 2.1, licensed under
  CC BY 4.0.
- The default access policy (`<Policy default>`) that `lpar-entrypoint` writes into `cupsd.conf` follows the default
  policy in CUPS's stock `cupsd.conf` (Apache-2.0, OpenPrinting).

It contains no code copied from the prior-art projects listed below.

## The container image

The published image (`ghcr.io/jmoore2333/legacy-printer-airprint-relay`) is an **aggregate**: the MIT-licensed files
from this repository, plus unmodified packages from Debian 13 "trixie", installed with `apt-get` from Debian's
archive when the image is built (see `image/Dockerfile`). Each Debian package keeps its own licence; the MIT licence
of this repository does not apply to them, and using them in this image does not change their terms. The image
therefore declares its licence as `NOASSERTION`. This file and the repository's `LICENSE` are included in the image
under `/usr/share/doc/legacy-printer-airprint-relay/`, next to each package's own
`/usr/share/doc/<package>/copyright`.

Main components:

| Component | Debian source package | Licence (summary) | Upstream |
| --- | --- | --- | --- |
| CUPS (scheduler, backends, client tools, `ipptool`) | `cups` | Apache-2.0 with an exception for GPL-2.0 / LGPL-2.0 software; a few files Zlib or BSD-2-Clause | [OpenPrinting CUPS](https://github.com/OpenPrinting/cups) |
| cups-filters (PDF and PostScript filters) | `cups-filters` | Mix by file: GPL-2.0-or-later, GPL-2.0-only, GPL-3.0, LGPL-2.1-or-later, MIT (Expat) and others | [OpenPrinting cups-filters](https://github.com/OpenPrinting/cups-filters) |
| Ghostscript | `ghostscript` | AGPL-3.0-or-later (some files under other free licences) | [Ghostscript](https://www.ghostscript.com/) |
| URW base 35 fonts (used by Ghostscript) | `fonts-urw-base35` | AGPL-3.0 with a font exception | [URW base35 fonts](https://github.com/ArtifexSoftware/urw-base35-fonts) |
| Poppler utilities | `poppler` | GPL-2.0 or GPL-3.0 (some files only one of them) | [Poppler](https://poppler.freedesktop.org/) |
| qpdf library | `qpdf` | Apache-2.0 (older code also Artistic-2.0) | [qpdf](https://github.com/qpdf/qpdf) |
| Avahi (mDNS / DNS-SD daemon and tools) | `avahi` | LGPL-2.1-or-later | [Avahi](https://avahi.org/) |
| nss-mdns | `nss-mdns` | LGPL-2.1-or-later | [nss-mdns](https://github.com/avahi/nss-mdns) |
| D-Bus | `dbus` | AFL-2.1 OR GPL-2.0-or-later (some files other free licences) | [D-Bus](https://www.freedesktop.org/wiki/Software/dbus/) |
| tini (init process) | `tini` | MIT | [tini](https://github.com/krallin/tini) |
| CA certificates | `ca-certificates` | MPL-2.0 (certificate data), GPL-2.0-or-later (scripts) | Debian |
| Debian base system | `debian:trixie-slim` base image | Various free-software licences, one per package | [Debian](https://www.debian.org/) |

The image contains about 140 Debian source packages in total, including the dependencies of the packages above.
Package versions change with every weekly rebuild. The licence summaries above are informational; each package's
Debian copyright file is authoritative.

### Listing the exact packages in an image

Every package in an image, with its exact source version:

```sh
docker run --rm --entrypoint dpkg-query ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest \
  -W -f '${source:Package} ${source:Version}\n' | sort -u
```

Published images also carry an SBOM (software bill of materials), which you can read without running the image:

```sh
docker buildx imagetools inspect ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest --format '{{ json .SBOM }}'
```

### Getting the source code and licence texts

All packages come from Debian, which publishes the complete corresponding source for every version it has ever
shipped:

- **Copyright and licence text** of a package version:
  `https://sources.debian.org/src/<source-package>/<version>/debian/copyright/`
  (for example [cups 2.4.10-3+deb13u2](https://sources.debian.org/src/cups/2.4.10-3+deb13u2/debian/copyright/)).
- **Browse or download the source:** [sources.debian.org](https://sources.debian.org/), or on any Debian system with
  `deb-src` entries enabled: `apt-get source <source-package>=<version>`.
- **Older versions** that have left the current archive: [snapshot.debian.org](https://snapshot.debian.org/), by
  package and version (`https://snapshot.debian.org/package/<source-package>/<version>/`), or the whole archive as
  it was at a point in time. The relay's packages match the image's build date (the `org.opencontainers.image.created`
  label and the build provenance). The base layer is the `debian:trixie-slim` digest recorded in the image's
  `org.opencontainers.image.base.digest` label and build provenance (the `BASE_IMAGE` build argument): every
  published build re-resolves `debian:trixie-slim` to its then-current digest, so it is usually not the digest
  pinned in `image/Dockerfile`.

**Written offer.** For at least three years after the last time a given image digest is published on ghcr.io, the
maintainer will provide anyone, on request via an
[issue](https://github.com/jmoore2333/legacy-printer-airprint-relay/issues) or [j@moore.nyc](mailto:j@moore.nyc), a
complete machine-readable copy of the corresponding source code of every GPL-, LGPL- or AGPL-licensed package in
that image, for no more than the cost of physically performing the distribution. The SBOM attached to each image
lists the exact package versions. The Debian locations above remain the quickest route.

## Trademarks

AirPrint, Apple, Bonjour, iPhone, iPad, Mac, macOS and iOS are trademarks of Apple Inc. Xerox and DocuPrint are
trademarks of Xerox Corporation. Other product and company names (for example Synology, QNAP, Unraid, TrueNAS,
Raspberry Pi, Proxmox, Docker and Portainer) are trademarks of their respective owners.

This project is not affiliated with, endorsed by or sponsored by Apple, Xerox or any of these companies. Product
names are used only to describe compatibility, for example "AirPrint-compatible".

## Prior art and credits

These projects solved similar problems and informed the design. None of their code is used here; this repository
was written from scratch under the MIT licence.

| Project | What it does | Licence |
| --- | --- | --- |
| [quadportnick/docker-cups-airprint](https://github.com/quadportnick/docker-cups-airprint) | CUPS + Avahi AirPrint container | GPL-3.0 |
| [chuckcharlie/cups-avahi-airprint](https://github.com/chuckcharlie/cups-avahi-airprint) | CUPS + Avahi AirPrint container | GPL-3.0 |
| [znetworkx/synology-airprint](https://github.com/znetworkx/synology-airprint) | AirPrint container for Synology (`znetwork/synology-airprint` image) | GPL-3.0 |
| [SickHub/docker-cups-airprint](https://github.com/SickHub/docker-cups-airprint) | AirPrint bridge container (`drpsychick/airprint-bridge` image) | GPL-3.0 |
| [sapireli/AirPrint_Bridge](https://github.com/sapireli/AirPrint_Bridge) | AirPrint sharing natively on macOS | MIT |
| [OpenPrinting/ps-printer-app](https://github.com/OpenPrinting/ps-printer-app) | PPD-less IPP Everywhere printer application for PostScript printers | Apache-2.0 |
| [tjfontaine/airprint-generate](https://github.com/tjfontaine/airprint-generate) | Generates Avahi service files for AirPrint (the TXT record idea) | No licence file (archived) |
