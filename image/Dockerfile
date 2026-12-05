# syntax=docker/dockerfile:1
# legacy-printer-airprint-relay: AirPrint relay for legacy network printers (CUPS + Avahi).
# Build from the repository root:  docker build -f image/Dockerfile -t legacy-printer-airprint-relay .
# SPDX-License-Identifier: MIT

# Pinned by digest (multi-arch index) for reproducible CI and local builds. Release and weekly builds
# (publish-image.yml) pass the then-current debian:trixie-slim digest as BASE_IMAGE, and the RUN below
# upgrades the base packages, so published images always carry current Debian security updates.
ARG BASE_IMAGE=debian:trixie-slim@sha256:a29215f6a35e51e22adffa17f89e9d2ef06214e64a2bad10d765c46aea49f11f
FROM ${BASE_IMAGE}

# cups provides the socket/lpd/ipp backends; cups-browsed is deliberately NOT installed.
# Only the per-package copyright files are kept under /usr/share/doc (-mindepth 2 keeps the
# /usr/share/doc/<pkg> symlinks that some packages, e.g. libgcc-s1, use for theirs).
# hadolint ignore=DL3005,DL3008
RUN set -eux; \
    export DEBIAN_FRONTEND=noninteractive; \
    apt-get update; \
    apt-get -y upgrade; \
    apt-get install -y --no-install-recommends \
      cups cups-client cups-filters cups-ipp-utils ghostscript poppler-utils \
      avahi-daemon avahi-utils libnss-mdns dbus tini ca-certificates; \
    apt-get purge -y --auto-remove cups-browsed 2>/dev/null || true; \
    rm -rf /var/lib/apt/lists/* /usr/share/man/* /usr/share/info/*; \
    find /usr/share/doc -mindepth 2 ! -type d ! -name copyright -delete; \
    find /usr/share/doc -mindepth 1 -type d -empty -delete; \
    rm -f /etc/avahi/services/*.service; \
    mkdir -p /usr/local/share/lpar/cups-skel; \
    cp -a /etc/cups/. /usr/local/share/lpar/cups-skel/

# Declared after the package layer so a new commit does not invalidate it. The relay's own code is
# MIT; the image bundles Debian packages under their own licences (GPL, LGPL, AGPL, ...), hence
# NOASSERTION. See THIRD_PARTY_NOTICES.md.
ARG VERSION=0.0.0-dev
ARG REVISION=unknown
LABEL org.opencontainers.image.title="legacy-printer-airprint-relay" \
      org.opencontainers.image.description="AirPrint relay for legacy network printers: CUPS + Avahi, configured entirely from environment variables" \
      org.opencontainers.image.source="https://github.com/jmoore2333/legacy-printer-airprint-relay" \
      org.opencontainers.image.documentation="https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.vendor="Jeremy Moore" \
      org.opencontainers.image.licenses="NOASSERTION"

COPY image/rootfs/ /
COPY profiles/*.env /usr/local/share/lpar/profiles/
# The relay's own licence and the notice for the Debian packages it bundles (incl. the source offer).
COPY LICENSE THIRD_PARTY_NOTICES.md /usr/share/doc/legacy-printer-airprint-relay/
RUN chmod 0755 /usr/local/bin/lpar-*; \
    printf '%s\n' "${VERSION}" > /usr/local/share/lpar/VERSION

VOLUME ["/etc/cups", "/var/spool/cups"]
EXPOSE 631/tcp 5353/udp
STOPSIGNAL SIGTERM
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 CMD ["/usr/local/bin/lpar-healthcheck"]
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/lpar-entrypoint"]
