## What and why

<!-- What does this change, and why? Link related issues, e.g. "Fixes #12". -->

## How it was tested

<!-- Tick what you ran. For hardware tests, name the printer, host platform and client devices. -->

- [ ] `make lint`
- [ ] `make build && make e2e`
- [ ] `make privacy`
- [ ] On real hardware:

## Checklist

- [ ] The PR title is a [Conventional Commit](https://www.conventionalcommits.org/) (`feat: …`, `fix: …`, `docs: …`); it becomes the commit message and the changelog entry.
- [ ] New or changed environment variables are updated in all five places: `image/rootfs/usr/local/bin/lpar-entrypoint`, `compose.yaml`, `examples/*/compose.yaml`, `.env.example` and `docs/wiki/Configuration-Reference.md`.
- [ ] User-visible behaviour changes are documented in `docs/wiki/`.
- [ ] Platform and feature claims use the Tested / Expected / Experimental wording from [CONTRIBUTING.md](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/CONTRIBUTING.md#status-wording-tested-expected-experimental).
- [ ] No vendor PPD files, real IP addresses, host names or personal data (examples use `192.0.2.10`, `192.0.2.20`, `printer.local`).
