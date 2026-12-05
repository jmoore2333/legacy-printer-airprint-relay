<!-- markdownlint-configure-file {
  "MD013": { "line_length": 120, "tables": false, "code_blocks": false },
  "MD033": { "allowed_elements": ["div", "picture", "source", "img", "details", "summary", "b"] },
  "MD041": false
} -->
<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
  <img src="assets/logo-light.svg" width="128" height="128"
       alt="legacy-printer-airprint-relay logo: a printer sending wireless signal arcs">
</picture>

# Legacy Printer AirPrint Relay

**Print from your iPhone, iPad and Mac to the old network printer that still works perfectly.**

[![CI](https://github.com/jmoore2333/legacy-printer-airprint-relay/actions/workflows/ci.yml/badge.svg)](https://github.com/jmoore2333/legacy-printer-airprint-relay/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/jmoore2333/legacy-printer-airprint-relay?sort=semver)](https://github.com/jmoore2333/legacy-printer-airprint-relay/releases/latest)
[![Platforms: linux/amd64, linux/arm64](https://img.shields.io/badge/platforms-linux%2Famd64%20%7C%20linux%2Farm64-blue)](#supported-platforms)
[![Synology DSM 7.4: Tested](https://img.shields.io/badge/Synology%20DSM%207.4-Tested-2ea44f)](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Portainer)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Website](https://legacyprinters.moore.nyc/) ·
[Quick start](#quick-start) ·
[Synology](#synology-and-portainer) ·
[Configuration](#configuration) ·
[Troubleshooting](#troubleshooting) ·
[Wiki](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki)

</div>

**legacy-printer-airprint-relay** is an AirPrint-compatible print server (a bridge) in Docker. It takes an old
network printer, such as a PostScript or PCL laser that accepts jobs over JetDirect port 9100, LPD or IPP, and
advertises it over Bonjour/mDNS, so iPhone, iPad and Mac print to it as they do to any AirPrint printer. You don't
install drivers or apps on the clients, and nothing goes through the cloud. The relay is a single CUPS + Avahi
container that runs on a Synology NAS (Portainer or Container Manager), a Raspberry Pi or any always-on Linux
machine on the same network, and you configure it entirely with environment variables.

## Quick start

You need Docker with Compose v2 or later on an always-on Linux host in the same network (subnet/VLAN) as your
iPhone, and a fixed IP address for the printer. First check that `sudo ss -tlnp | grep ':631 '` prints nothing; if
it does, stop the host's own CUPS or set `CUPS_PORT`. If the host runs its own Avahi/Bonjour (Raspberry Pi OS,
Synology, desktop Linux), leave it running and leave `AVAHI_HOSTNAME` empty: the relay shares the host's name.

The default profile sends PostScript. If your printer understands only PCL, also set `PPD_MODEL` (see
[Printer profiles](#printer-profiles)). `nano` below stands for any text editor.

```sh
mkdir airprint-relay && cd airprint-relay
curl -fsSLO https://raw.githubusercontent.com/jmoore2333/legacy-printer-airprint-relay/main/compose.yaml
curl -fsSL -o .env https://raw.githubusercontent.com/jmoore2333/legacy-printer-airprint-relay/main/.env.example
nano .env               # REQUIRED: set PRINTER_URI to your printer, e.g. socket://192.0.2.10:9100
docker compose up -d
docker compose logs -f  # wait for "[lpar] ready: queue 'legacy-printer' -> ..."
```

Press Ctrl+C to leave the log. `docker compose ps` shows the container as `healthy` once the printer is announced
on the network, which can take up to a minute.

Then print. On an iPhone or iPad, open **Share › Print** and select **Legacy Printer**. On a Mac, the printer is
listed under **System Settings › Printers & Scanners** when you add a printer. To update later, run
`docker compose pull && docker compose up -d`. For more detail, see the
[Quick Start](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Quick-Start) guide.

> [!NOTE]
> AirPrint discovery uses multicast DNS, and multicast does not cross Docker's NAT. That is why `compose.yaml` uses
> `network_mode: host`. For alternatives, see
> [Networking: Host vs Macvlan](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Networking-Host-vs-Macvlan).

### Synology and Portainer

In Portainer, go to **Stacks › Add stack**, paste [`compose.yaml`](compose.yaml), set `PRINTER_URI` (and any
other variables) under **Environment variables**, then select **Deploy the stack**. DSM has two quirks to know
about:

- DSM runs its own CUPS service, which can hold port 631. Stop it, or set `CUPS_PORT`.
- DSM's Bonjour service already announces the NAS name. Leave `AVAHI_HOSTNAME` empty so the relay shares it
  (tested); the `Detected another IPv4 mDNS stack` warning in the logs is harmless.

The step-by-step guides cover both:
[Synology + Portainer](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Portainer),
[Synology Container Manager](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Container-Manager),
and [Migrating from synology-airprint](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Migrating-from-synology-airprint).

### Build it yourself

You need Docker, Git and Make. The tests use a simulated JetDirect printer, so you don't need a real printer.

```sh
git clone https://github.com/jmoore2333/legacy-printer-airprint-relay.git && cd legacy-printer-airprint-relay
make build   # image legacy-printer-airprint-relay:dev for this machine
make e2e     # end-to-end suite against that image (about 6 minutes)
```

To run your own build with `compose.yaml`, tag it with the published name:
`make build IMAGE=ghcr.io/jmoore2333/legacy-printer-airprint-relay:local`, then
`LPAR_IMAGE_TAG=local docker compose up -d` (with `PRINTER_URI` set in `.env`, as in the quick start).

## Why this one

- **Jobs wait while the printer is off.** If you print while the printer is switched off, the job waits and
  prints when the printer comes back (up to 7 days with `socket://`). It is not cancelled after the usual CUPS
  limit of 3 hours. [Details](#printer-off-jobs-wait).
- **iOS offers only the paper you actually load.** Set `PAPER_SIZE=Letter` (or `A4`) and that is the only size
  the iPhone print sheet offers, instead of A4/A5/A6 on a Letter printer.
  [Details](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Paper-Size-and-iOS).
- **Configured entirely by environment variables.** There is no CUPS web console step and no manual `lpadmin`.
  The queue, driver and AirPrint advertisement are rebuilt from your settings every time the container starts.
- **Self-checks at start.** Before it advertises the printer, the relay asks its own queue over IPP whether it
  offers the paper size and PDF support you configured (plus duplex and colour mode with the built-in driver).
  A bad setting stops the container with a readable `[lpar] ERROR: …` message.
- **Multi-arch image, rebuilt weekly.** `ghcr.io/jmoore2333/legacy-printer-airprint-relay` is built on Debian
  `trixie-slim` for `linux/amd64` and `linux/arm64`, and rebuilt every week (while the repository is active) to
  pick up Debian security fixes.
- **MIT-licensed code, written from scratch.** The image bundles unmodified Debian packages under their own
  licences, some of them GPL or AGPL (for example Ghostscript); see [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES.md).
- **Tested on real hardware and by automated tests.** It runs on Synology DSM 7.4 with Portainer, driving a
  Xerox DocuPrint N17b, and an end-to-end suite covers printer off/on, container re-creation during an outage,
  real multicast mDNS and more.

## How it works

```mermaid
flowchart LR
    C["iPhone · iPad · Mac"]
    subgraph H["Relay host: Synology, Linux, Raspberry Pi (host network)"]
        subgraph R["legacy-printer-airprint-relay container"]
            A["Avahi<br/>advertises the AirPrint printer"]
            Q["CUPS queue<br/>converts the job for the printer"]
            S[("Spool volume<br/>jobs wait here while the printer is off")]
        end
    end
    P["Legacy network printer<br/>PostScript or PCL"]
    C -- "mDNS 5353/udp: discover" --> A
    C -- "IPP 631/tcp: print" --> Q
    Q <--> S
    Q -- "socket 9100 / LPD / IPP" --> P
```

Avahi announces the CUPS queue on your network with the Bonjour records iOS and macOS look for, including the
`_universal` subtype. The phone sends the job to CUPS over IPP. CUPS converts it for the printer's language and
delivers it over raw socket (JetDirect, port 9100), LPD or IPP. If the printer is off, the job waits in the spool
until the printer is back. Read more in
[How It Works](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/How-It-Works).

## Supported platforms

**Tested** means run on real hardware for printers and client devices (iPhone, iPad, Mac, Windows, Android), and
exercised by the automated end-to-end suite or on real hardware for software and platform behaviour.
**Expected** means it should work by design but has not been validated yet (reports welcome).
**Experimental** means there are known caveats, it needs extra setup, or it has not been validated.

| Relay host | Status | Notes | Guide |
| --- | --- | --- | --- |
| Synology DSM 7.4 (x86_64) with Portainer | **Tested** | Other DSM 7.2+ versions and arm64 models: Expected | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Portainer) |
| Synology DSM 7.2+ with Container Manager | Expected | Same Docker engine as above | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Container-Manager) |
| Docker Engine + Compose (linux/amd64, linux/arm64) | **Tested** | The image runs the e2e suite (linux/amd64 in CI, linux/arm64 locally); the host-networking `compose.yaml` deployment is Tested on Synology; your distribution and LAN are Expected | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Docker-Compose-Linux) |
| Raspberry Pi OS, 64-bit | Expected | arm64 image only (no armv7) | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Raspberry-Pi) |
| Unraid | Expected | Host network | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Unraid) |
| TrueNAS SCALE 24.10+ | Expected | Custom app via YAML | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-TrueNAS-SCALE) |
| QNAP Container Station 3 | Expected | Compose application | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-QNAP) |
| Proxmox VE | Expected | Docker in a VM or LXC | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Proxmox) |
| macOS host | Experimental | No LAN multicast from Docker Desktop; testing only | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-macOS) |
| Windows host | Experimental | Not recommended (no reliable LAN multicast) | [Install](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Windows) |
| macvlan / ipvlan networking | Experimental | Gives the container its own LAN IP | [Guide](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Networking-Host-vs-Macvlan) |

| Clients | Status |
| --- | --- |
| iPhone (AirPrint) | **Tested** |
| Mac (macOS) | **Tested** |
| iPad (AirPrint) | Expected |
| Windows (Microsoft IPP Class Driver), Android (Default Print Service / Mopria), Linux (driverless IPP) | Expected |
| Devices on another VLAN or subnet (unicast configuration profile) | Experimental |

| Printers | Status |
| --- | --- |
| Xerox DocuPrint N17b (with duplex unit) over `socket://…:9100` | **Tested** |
| Xerox DocuPrint N17 (without duplex unit) | Expected |
| Other PostScript printers (`generic-postscript` profile) | Expected |
| PCL printers via `PPD_MODEL`, and the `lpd://` and `ipp://` backends | Expected |

See [Clients](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Clients) and the
[Compatibility List](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Compatibility-List). If you
get it working somewhere new, please add your setup there.

## Configuration

Only `PRINTER_URI` is required. These are the settings most people touch:

| Variable | Default | What it does |
| --- | --- | --- |
| `PRINTER_URI` | *(required)* | How to reach the printer: `socket://192.0.2.10:9100`, `lpd://192.0.2.10/queue` or `ipp://192.0.2.10/ipp/print`. `socket://` options need a `/` before `?`, as in `socket://192.0.2.10:9100/?snmp=false` |
| `PRINTER_PROFILE` | `generic-postscript` | Built-in [printer profile](#printer-profiles) |
| `PAPER_SIZE` | `Letter` | The paper you load: `Letter`, `Legal`, `Executive`, `A4` or `A5` (case-sensitive). iOS offers only this size |
| `EXTRA_PAPER_SIZES` | *(empty)* | More sizes to offer, comma-separated, e.g. `Legal` |
| `DUPLEX` | from profile | `true` if a duplex unit is installed, which enables two-sided printing (built-in driver only) |
| `AIRPRINT_NAME` | `PRINTER_INFO` (`Legacy Printer`) | Name shown on iPhone, iPad and Mac |
| `QUEUE_NAME` | `legacy-printer` | The queue is reached at `ipp://<host>:631/printers/<QUEUE_NAME>` |
| `MAX_JOB_TIME` | `0` | Seconds before a waiting job is cancelled. `0` means never |
| `CUPS_ADMIN_PASSWORD` | *(empty: admin off)* | Turns on the CUPS admin pages for the LAN. At least 8 characters |
| `CUPS_PORT` | `631` | IPP and web port. Change it if the host already uses 631 |
| `AVAHI_HOSTNAME` | host name | Leave empty, even if the host runs its own Avahi/Bonjour. Set it (letters, digits, hyphens, e.g. `nas-airprint`) only for a second relay on the same host or as a last resort. Not the display name |
| `ALLOWED_NETWORKS` | *(empty)* | Extra subnets allowed to print, e.g. a Wi-Fi VLAN `192.0.2.0/24` |

Settings are applied on every start. To change one, edit `.env` and run `docker compose up -d` again. Changes
made in the CUPS web UI are overwritten. `compose.yaml` already passes every variable, so setting it in `.env` is
enough (adding it to `environment:` again would stop Compose with a duplicate-key error). All variables are
documented in the
[Configuration Reference](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Configuration-Reference)
and in [`.env.example`](.env.example).

## Printer profiles

A profile fills in the model settings (`MODEL_NAME`, `LANGUAGE_LEVEL`, `RESOLUTION`, `COLOR`, `DUPLEX`) for a
printer family. A variable you set yourself always overrides the profile's value.

| `PRINTER_PROFILE` | For |
| --- | --- |
| `generic-postscript` | Most monochrome PostScript lasers: Level 2, 600 dpi, one-sided |
| `xerox-docuprint-n17` | Xerox DocuPrint N17 / N17b: Level 2, 600 dpi, duplex on (set `DUPLEX=false` if your printer has no duplex unit) |

If neither profile fits your printer, you have three options:

- **Use your own vendor PPD.** Uncomment the `./ppd:/ppd:ro` volume in `compose.yaml` and set
  `PPD_FILE=/ppd/your-printer.ppd`.
- **Use a driver CUPS already has.** For example, `PPD_MODEL=drv:///sample.drv/laserjet.ppd` works for PCL
  printers. `docker compose exec airprint-relay lpinfo -m` lists the drivers.
- **Start a profile from a PPD.** [`scripts/profile-from-ppd.sh`](scripts/profile-from-ppd.sh) summarises a
  vendor PPD and writes a starter `profiles/<name>.env`.

With `PPD_FILE` or `PPD_MODEL`, that driver decides duplex, colour, resolution and margins: `DUPLEX`, `COLOR`,
`RESOLUTION` and `PAGE_MARGIN` apply to the built-in driver only. Every size in `PAPER_SIZE` and
`EXTRA_PAPER_SIZES` must be one the driver offers, and a PPD that needs the vendor's own filter program
(`*cupsFilter` lines) works only if that program is in the image.

For more, see [Printer Profiles](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Printer-Profiles) and
[Create a Printer Profile](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Create-a-Printer-Profile).
To have an AI coding agent do the work, give it the
[Agent Guide](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Agent-Guide-Printer-Profile).

## Printer off? Jobs wait

If you print while the printer is off, the job waits and then prints when you switch the printer on, even hours
later (tested on a Synology NAS with a 3½-hour outage). Three layers make that work:

1. **The connection keeps retrying.** With `socket://`, CUPS tries to reconnect every 5 to 30 seconds for up to
   7 days per attempt (after that, the retries in point 3 apply). Meanwhile the job shows *waiting for printer*.
2. **Nothing cancels the waiting job.** Stock CUPS cancels a job that has been running for 3 hours
   (`MaxJobTime`). This relay sets `MAX_JOB_TIME=0`, which means never. Set a number of seconds if you would
   rather have old jobs expire.
3. **Jobs survive restarts and a killed container.** The spool is a named volume, and a job is written to it as
   soon as it is accepted, so waiting jobs survive container restarts, re-creation and even a hard kill
   (**Tested**). A power cut of the host and a printer that drops out in the middle of a job are Expected, not
   validated yet: the job is already on disk, and CUPS retries an interrupted job `JOB_RETRY_LIMIT` (5) times,
   `JOB_RETRY_INTERVAL` (300 s) apart.

The end-to-end suite covers waiting jobs being delivered when the printer comes back, re-creating and killing the
container during an outage, and the `MAX_JOB_TIME` setting. The `lpd://` and `ipp://` backends have their own retry
behaviour, which hasn't been tested (Expected). For the full explanation, see
[Printer Off and Job Retention](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Printer-Off-and-Job-Retention).

## Troubleshooting

Start with `docker compose logs airprint-relay` and `docker compose exec airprint-relay lpar-status`. The
`lpar-status` command shows the queue, waiting jobs, the advertised IPP attributes and the mDNS records.

| Symptom | Fix |
| --- | --- |
| The printer doesn't appear on the iPhone | Keep host networking, and put the relay and the phone on the same subnet/VLAN, because mDNS doesn't cross routers. To check from a Mac, run `dns-sd -B _ipp._tcp`. On Linux, run `avahi-browse -rt _ipp._tcp` |
| The logs show `Host name conflict, retrying with <name>-2` | Once at start, then quiet: harmless, the printer is announced as `<name>-2.local` and still works. If the number keeps climbing (`-3`, `-4`, …): keep `AVAHI_INTERFACES=auto` or name your LAN interface, and clear `AVAHI_HOSTNAME` if you set it. A `Detected another IPv4 mDNS stack` warning is harmless |
| `[lpar] ERROR: TCP port 631 is already in use` | The host has its own CUPS (Synology DSM does). Stop it, or set `CUPS_PORT=8631` |
| The iPhone offers the wrong paper sizes | Set `PAPER_SIZE` (and `EXTRA_PAPER_SIZES` if needed), then run `docker compose up -d` |
| The container stops with `[lpar] ERROR: …` | The message names the setting to fix. Edit `.env`, then run `docker compose up -d` |
| `self-check failed` when using a vendor PPD | The PPD doesn't offer what you configured. Fix the settings, or set `SELFCHECK=warn` while you work on it |
| Jobs stay *waiting for printer* | This is normal while the printer is off. If it is on, check the IP in `PRINTER_URI` and run `nc -vz 192.0.2.10 9100` from the host |
| The CUPS admin page is refused | Remote admin is off unless `CUPS_ADMIN_PASSWORD` is set. The status pages at `http://192.0.2.20:631` still work. With a password set, use `https://192.0.2.20:631/admin` and accept the self-signed certificate: plain `http://` returns `426 Upgrade Required` |

For more symptoms and fixes, see the full
[Troubleshooting](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Troubleshooting) guide.

## FAQ

<details>
<summary><b>Do I need drivers or an app on my iPhone, iPad or Mac?</b></summary>

No. The relay looks like a native AirPrint printer, so iOS and macOS use their built-in printing. The only driver
is inside the container.

</details>

<details>
<summary><b>Will my printer work?</b></summary>

It very likely will if it accepts PostScript, or PCL with `PPD_MODEL`, over port 9100, LPD or IPP. Check the
[Compatibility List](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Compatibility-List), and
add your printer once it works.

</details>

<details>
<summary><b>Why does it need host networking?</b></summary>

iPhones find printers with multicast DNS, and multicast doesn't pass through Docker's default bridge network.
macvlan or ipvlan networking also works and gives the container its own IP address. It is Experimental; see
[Networking: Host vs Macvlan](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Networking-Host-vs-Macvlan).

</details>

<details>
<summary><b>Can I print from another VLAN, or over the internet?</b></summary>

Printing over the internet isn't supported: the relay is LAN-only by design. To print from another VLAN, add that
VLAN's subnet to `ALLOWED_NETWORKS` and let mDNS reach it (for example, with an mDNS reflector on your router).
An Apple configuration profile that points at the relay's address is an Experimental alternative. See
[Clients](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Clients).

</details>

<details>
<summary><b>I already use another CUPS AirPrint container. Why switch?</b></summary>

This relay adds three things: jobs wait while the printer is off, iOS offers the correct paper sizes, and the
whole configuration lives in environment variables. Moving over takes a few minutes; see
[Migrating from synology-airprint](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Migrating-from-synology-airprint)
and the [FAQ](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/FAQ).

</details>

## Security

The relay is designed for your local network only.

- **Never** port-forward 631 or put it behind a reverse proxy. If your hosts have global IPv6 addresses, firewall
  port 631.
- Printing is allowed from localhost, the subnets of the host's LAN interface (`ALLOWED_INTERFACES=auto`, so not
  from other Docker networks on the host) and any `ALLOWED_NETWORKS`. One exception: if the host has no default
  route, or the route goes through a VPN tunnel, `auto` cannot tell which interface is the LAN. It then allows
  every local subnet, Docker networks included, and logs a warning; set `ALLOWED_INTERFACES` to the LAN interface.
  The log line `[lpar] print access:` shows the rule in force.
- Remote administration is **off** unless you set `CUPS_ADMIN_PASSWORD`. If you turn it on, the admin pages are
  served only over HTTPS (`https://<host>:631/admin`, self-signed certificate); printing stays plain IPP. Leaving
  it off and configuring the relay with environment variables is still simplest.
- The image doesn't install `cups-browsed`, so the 2024 cups-browsed remote-code-execution chain doesn't apply.
  The weekly rebuild picks up Debian security updates.
- Inside the container, CUPS runs as root because it needs to bind port 631. It drops to the `lp` user to run
  filters. The compose files drop every Linux capability except the few cupsd and Avahi need (no `NET_RAW`) and
  set `no-new-privileges`.

For more, see the [Security](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Security) page.

## Prior art and alternatives

This project builds on ideas from these projects. It uses none of their code; it is an independent implementation
under the MIT licence.

- [quadportnick/docker-cups-airprint](https://github.com/quadportnick/docker-cups-airprint): CUPS + Avahi AirPrint
  container
- [chuckcharlie/cups-avahi-airprint](https://github.com/chuckcharlie/cups-avahi-airprint): CUPS + Avahi AirPrint
  container
- [znetworkx/synology-airprint](https://github.com/znetworkx/synology-airprint) (`znetwork/synology-airprint`
  image): AirPrint for Synology NAS
- [SickHub/docker-cups-airprint](https://github.com/SickHub/docker-cups-airprint) (`drpsychick/airprint-bridge`
  image): AirPrint bridge container
- [sapireli/AirPrint_Bridge](https://github.com/sapireli/AirPrint_Bridge): macOS-native AirPrint sharing
- [OpenPrinting/ps-printer-app](https://github.com/OpenPrinting/ps-printer-app): PostScript Printer Application, a
  possible future path that doesn't need PPDs
- [tjfontaine/airprint-generate](https://github.com/tjfontaine/airprint-generate): the original idea of generating
  AirPrint TXT records for Avahi

If the always-on machine is a Mac, macOS's own **Printer Sharing** of a locally added printer is a simpler
alternative.

## Contributing

Issues and pull requests are welcome. Reports that move a platform or printer from Expected to Tested are
especially helpful. Before opening a pull request, run `make lint` and `make e2e`. To add a printer, start with
[Create a Printer Profile](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Create-a-Printer-Profile).
For the rest, see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 Jeremy Moore. The container image bundles Debian packages such as CUPS, Avahi and
Ghostscript under their own licences; see [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES.md).

AirPrint, Bonjour, iPhone, iPad, Mac and macOS are trademarks of Apple Inc., registered in the U.S. and other
countries. Xerox is a trademark of Xerox Corporation. Synology is a trademark of Synology Inc. All other trademarks
belong to their respective owners. This is an independent project, not affiliated with or endorsed by Apple,
Xerox or Synology.
