# Configuration Reference

Every setting the relay understands is an environment variable. This page lists all of them, along with the
volumes and ports, and explains what gets rebuilt every time the container starts.

The source of truth is the entrypoint
([`lpar-entrypoint`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/image/rootfs/usr/local/bin/lpar-entrypoint)).
[`.env.example`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/.env.example) and
[`compose.yaml`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/compose.yaml) mirror it.

## How configuration is resolved

1. **Explicit environment** wins. This means anything you set in `.env`, under Portainer's "Environment
   variables", or with `docker run -e`.
2. **The printer profile** comes next. `PRINTER_PROFILE=<name>` loads
   `/usr/local/share/lpar/profiles/<name>.env`, baked into the image from
   [`profiles/`](https://github.com/jmoore2333/legacy-printer-airprint-relay/tree/main/profiles). A profile only
   fills variables you left unset.
3. **Built-in defaults** (the tables below) cover everything else.

> [!IMPORTANT]
> **An empty value counts as unset.** `compose.yaml` passes every variable you don't set as an empty string, so
> `DUPLEX=` means "use the profile or the default", not "false". To override a profile, give the value
> explicitly, for example `DUPLEX=false`.

Other rules:

- **Booleans** accept `true`/`false`, `yes`/`no`, `on`/`off` and `1`/`0` in any case. An empty value means the
  default. Anything else stops the container with an error.
- **Validation fails fast.** A bad value stops the container before CUPS starts, and the log shows one readable
  line starting with `[lpar] ERROR:`. See [Troubleshooting](Troubleshooting#the-container-exits-right-after-starting).
- **Changes take effect when the container is re-created**, for example with `docker compose up -d` or Portainer's
  "Update the stack". A plain restart keeps the environment the container was created with.

`compose.yaml` and the example compose files already pass every variable on this page to the container
(`LPAR_IMAGE_TAG` is read by the compose file itself), so set values in `.env` or in Portainer's environment
variables. Don't add them to `environment:` a second time: a duplicate key stops Compose with
`mapping key "…" already defined`.

## Minimal example

```dotenv
# .env next to compose.yaml
PRINTER_URI=socket://192.0.2.10:9100
PRINTER_PROFILE=xerox-docuprint-n17
PAPER_SIZE=Letter
AIRPRINT_NAME=Office Laser
PRINTER_LOCATION=Office
```

## Printer connection

| Variable | Default | Allowed values | What it does | Example |
| --- | --- | --- | --- | --- |
| `PRINTER_URI` | **required** | Any CUPS device URI with `scheme://` | Where the relay sends jobs. A user name and password, if the printer needs them, go before the host (`ipp://user:password@192.0.2.10/ipp/print`) and are masked in the logs and in `lpar-status`. Inside them, write `@` as `%40` and `/` as `%2F`; the relay refuses a URI with a raw one. | `socket://192.0.2.10:9100` |

Common URI forms:

| Printer speaks | URI | Status |
| --- | --- | --- |
| Raw socket / JetDirect / "port 9100" | `socket://192.0.2.10:9100` | **Tested** (Xerox DocuPrint N17b) |
| LPD / LPR | `lpd://192.0.2.10/queue` (the queue name comes from the printer's manual, often `lp` or `PASSTHRU`) | Expected |
| IPP | `ipp://192.0.2.10/ipp/print` (the path varies by printer) | Expected |

**`socket://` options need a `/` before the `?`.** CUPS rejects `socket://host:9100?opt` as a bad device URI, so the relay
refuses it at start-up:

```dotenv
PRINTER_URI=socket://192.0.2.10:9100/?snmp=false   # correct
PRINTER_URI=socket://192.0.2.10:9100?snmp=false    # rejected
```

LPD options follow the queue name directly, as in `lpd://192.0.2.10/queue?format=l`.

`contimeout` (seconds) sets how long the socket backend keeps retrying an unreachable printer. The default is
7 days. **Lowering it shortens how long jobs wait for a switched-off printer:** when it runs out, `retry-job` holds
the job for `JOB_RETRY_INTERVAL` (300 s) and aborts it after `JOB_RETRY_LIMIT` (5) failed attempts, so a job is
discarded after about (`JOB_RETRY_LIMIT` + 1) × `contimeout` plus the retry waits: for a 60-second `contimeout`,
about half an hour. Leave it at the 7-day default if the printer is sometimes off. See
[Printer-Off-and-Job-Retention](Printer-Off-and-Job-Retention).

> [!TIP]
> Give the printer a fixed address, such as a DHCP reservation on your router. If its IP changes, jobs wait
> forever for a printer that isn't there.

## Printer model and driver

| Variable | Default | Allowed values | What it does | Example |
| --- | --- | --- | --- | --- |
| `PRINTER_PROFILE` | none (`compose.yaml` passes `generic-postscript`) | `generic-postscript`, `xerox-docuprint-n17`, or any profile in the image | Pre-fills the model variables below. See [Printer-Profiles](Printer-Profiles). | `xerox-docuprint-n17` |
| `PAPER_SIZE` | `Letter` | `Letter`, `Legal`, `Executive`, `A4`, `A5` (case-sensitive) | The paper loaded in the printer. It becomes the PPD default, cupsd's `DefaultPaperSize`, and the first entry of `ReadyPaperSizes`, which is what iOS offers. With `PPD_FILE`/`PPD_MODEL`, the PPD must offer this size or start-up fails. | `A4` |
| `EXTRA_PAPER_SIZES` | empty | Comma-separated list from the same five names | Extra sizes to offer. They're added to the template PPD and to `ReadyPaperSizes`. With `PPD_FILE`/`PPD_MODEL`, the PPD must offer each of them or start-up fails. See [Paper-Size-and-iOS](Paper-Size-and-iOS) before using this. | `Legal,Executive` |
| `DUPLEX` | `false` (`xerox-docuprint-n17`: `true`) | boolean | **Template only.** Says a duplex unit is installed, so clients offer two-sided printing (long and short edge). | `true` |
| `COLOR` | `false` | boolean | **Template only.** Says it's a colour PostScript printer. When `false`, the queue advertises monochrome only. | `false` |
| `MODEL_NAME` | `Generic PostScript Printer` | 1–120 characters: letters, digits, spaces and `. / + -` (what a PPD's `*ModelName` allows) | Model name in the template PPD. It's shown as `ty=`/`product=` in Bonjour and as the make and model over IPP. | `Xerox DocuPrint N17` |
| `MANUFACTURER` | `Generic` | Same characters as `MODEL_NAME`, not empty | **Template only.** Manufacturer in the PPD. | `Xerox` |
| `LANGUAGE_LEVEL` | `2` | `2` or `3` | **Template only.** The PostScript language level the printer supports. Use 2 if unsure. | `3` |
| `RESOLUTION` | `600` | Whole number (dpi), at least 1 | **Template only.** Printer resolution. | `1200` |
| `PAGE_MARGIN` | `12` | Whole number (points, 1/72 inch) | **Template only.** Unprintable margin on every edge (the PPD's `ImageableArea`). It must leave a printable area on every configured paper size. | `18` |
| `PPD_FILE` | empty | Path *inside the container* to a readable `.ppd` | Use your own vendor PPD instead of the template. Mount it first (see [Volumes](#volumes)). Can't be combined with `PPD_MODEL`. | `/ppd/my-printer.ppd` |
| `PPD_MODEL` | empty | A CUPS model name from `lpinfo -m` | Use a driver that ships with the image instead of the template, for example for PCL printers. Can't be combined with `PPD_FILE`. | `drv:///sample.drv/laserjet.ppd` |
| `SELFCHECK` | `strict` | `strict` or `warn` | After provisioning, an IPP self-check asks the queue for its attributes and confirms that it is accepting jobs and shared, that `media-default` and `media-ready` are the configured `PAPER_SIZE`, and that it accepts PDF. With the built-in template it also checks colour (`COLOR`) and duplex sides (`DUPLEX`). With `strict`, a failure stops the container. With `warn`, it only logs a warning, which helps while you try out a vendor PPD. | `warn` |

"Template only" means the setting shapes the built-in generic PostScript PPD. When you use `PPD_FILE` or
`PPD_MODEL`, the PPD decides colour, duplex, resolution and margins, and the self-check skips colour and duplex (it
still checks that the queue is accepting jobs and shared, the paper size and PDF support).

To list the drivers that ship with the image:

```sh
docker compose exec airprint-relay lpinfo -m | grep -iE 'postscript|pcl|laserjet'
```

That list includes `drv:///sample.drv/generic.ppd` (Generic PostScript), `drv:///sample.drv/laserjet.ppd`
(HP LaserJet PCL 4/5) and `drv:///sample.drv/generpcl.ppd` (Generic PCL Laser Printer).

## How the printer appears to clients

| Variable | Default | Allowed values | What it does | Example |
| --- | --- | --- | --- | --- |
| `QUEUE_NAME` | `legacy-printer` | Letters, digits, `-`, `_`; at most 127 characters | The CUPS queue name. The printer's address becomes `ipp://<relay>:<CUPS_PORT>/printers/<QUEUE_NAME>`. | `office-laser` |
| `PRINTER_INFO` | `Legacy Printer` | Free text | The queue description (`printer-info`). Also the default for `AIRPRINT_NAME`. | `Office laser printer` |
| `PRINTER_LOCATION` | empty | Free text | The queue location. When set, it's also advertised as Bonjour `note=`. | `Office, 2nd floor` |
| `AIRPRINT_NAME` | value of `PRINTER_INFO` | Free text, at most 63 bytes (the Bonjour limit; accented letters count as 2 or more), no control characters | The name shown in the iOS and macOS printer lists (the Bonjour service name). Macs that added a printer via Bonjour remember it by this name; see [Migrating-from-synology-airprint](Migrating-from-synology-airprint). | `Office Laser` |

## Printer-off behaviour

| Variable | Default | Allowed values | What it does | Example |
| --- | --- | --- | --- | --- |
| `MAX_JOB_TIME` | `0` | Whole number (seconds) | cupsd's `MaxJobTime`: a job still not printed this many seconds after cupsd started sending it is cancelled. `0` means never. CUPS's own default is 10800 (3 h), which would cancel jobs waiting overnight for a switched-off printer. | `86400` |
| `JOB_RETRY_LIMIT` | `5` | Whole number | How many times a job is retried after the backend fails, for example when the printer goes off in the middle of a job. Sets cupsd's `JobRetryLimit`. | `10` |
| `JOB_RETRY_INTERVAL` | `300` | Whole number (seconds) | How long to wait between those retries (`JobRetryInterval`). | `600` |

See [Printer-Off-and-Job-Retention](Printer-Off-and-Job-Retention) for how these work together with the socket
backend's `contimeout` (lowering it makes jobs for a switched-off printer get aborted much sooner).

## Administration and network access

| Variable | Default | Allowed values | What it does | Example |
| --- | --- | --- | --- | --- |
| `CUPS_ADMIN_PASSWORD` | empty (remote admin **off**) | At least 8 characters. `change-me`, `changeme`, `admin`, `password`, `cups` and `printer` are rejected in any case, and so are line breaks and other control characters. | Turns on the CUPS admin pages from the LAN, over HTTPS only (`https://<relay>:631/admin`, self-signed certificate) with Basic auth; plain `http://` gets `426 Upgrade Required`. When empty, administration works only from inside the container. | (a long random string) |
| `CUPS_ADMIN_PASSWORD_FILE` | empty | Path to a readable file | Reads the password from the first line of a file, for example a Docker secret (a Windows line ending is ignored). Takes precedence over `CUPS_ADMIN_PASSWORD`. | `/run/secrets/cups_admin_password` |
| `CUPS_ADMIN_USER` | `admin` | Lowercase letters, digits, `-`, `_`, starting with a letter; not `root` and not an account the image already has (such as `lp`) | The admin user name. Used only when a password is set. | `printadmin` |
| `ALLOWED_INTERFACES` | `auto` | `auto`, `all`, or comma-separated interface names | Whose subnets may print (and administer, if enabled), besides `localhost`. `auto`: the subnets of the interfaces the printer is announced on, that is the interfaces listed in `AVAHI_INTERFACES`, or else the interface holding the default route, which is your LAN; Docker/VM bridges and overlay networks on the host are refused. If there is no default route, or it goes through a point-to-point VPN interface, `auto` falls back to `all`. `all`: every subnet of every interface on the host (CUPS `@LOCAL`), which with host networking includes every Docker bridge. The log line `[lpar] print access:` shows the rule in force. | `eth0,eth1` |
| `ALLOWED_NETWORKS` | empty | Comma-separated IPv4/IPv6 addresses or CIDRs (prefix 1–32, or 1–128 for IPv6; `/0` and dotted netmasks such as `/255.255.255.0` are rejected) | Who else may print (and administer, if enabled), in addition to the subnets above. Add other VLANs or subnets here. | `192.0.2.0/24,198.51.100.0/24` |
| `CUPS_SERVER_ALIAS` | empty | Comma-separated host names (letters, digits, `.`, `-`) | Extra host names the CUPS web server accepts in the `Host:` header. `*` is rejected because it allows DNS rebinding. | `printer.example.net` |
| `WEB_INTERFACE` | `true` | boolean | Turns the CUPS web UI on or off. Printing over IPP works either way. | `false` |
| `CUPS_PORT` | `631` | 1–65535 | The TCP port for IPP and the web UI. Change it if the host already uses 631, for example DSM's own CUPS (the relay then stops at start with `TCP port 631 is already in use`). Bonjour advertises the port, so AirPrint clients follow it automatically. | `8631` |

Security notes, including why leaving admin off is recommended, are on the [Security](Security) page.

**Using a Docker secret for the admin password** (this works with plain Docker Compose, no Swarm; checked by hand,
not part of the automated tests). Set the path like any other variable, in `.env` or Portainer's environment
variables:

```dotenv
CUPS_ADMIN_PASSWORD_FILE=/run/secrets/cups_admin_password
```

Then add only the two `secrets:` blocks to the compose file. `CUPS_ADMIN_PASSWORD_FILE` is already in its
`environment:` block, so don't add it there again:

```yaml
services:
  airprint-relay:
    # ...everything else unchanged...
    secrets:
      - cups_admin_password
secrets:
  cups_admin_password:
    file: ./cups_admin_password.txt
```

Keep that file out of version control (this repository's `.gitignore` ignores `cups_admin_password.txt`).

With plain Compose you can instead put exactly these lines in a `compose.override.yaml` next to `compose.yaml`;
Compose merges it automatically.

## mDNS / Bonjour

| Variable | Default | Allowed values | What it does | Example |
| --- | --- | --- | --- | --- |
| `AVAHI_MODE` | `container` | `container` or `off` | `container`: the bundled Avahi advertises the queue for AirPrint. `off`: nothing is advertised, and you advertise the queue another way. See [Install-macOS](Install-macOS) and [Networking-Host-vs-Macvlan](Networking-Host-vs-Macvlan). | `off` |
| `AVAHI_HOSTNAME` | the container's host name, which with host networking is the host's name | A host name: letters, digits and `-`, at most 63 characters, without `.local` | The host name Avahi announces (`<name>.local`). This is not the name shown on iPhones (that is `AIRPRINT_NAME`). Leave it empty, also when the host runs its own Avahi/Bonjour (Synology DSM, TrueNAS, Unraid, Raspberry Pi OS): both then announce the same name with the same address, which is not an mDNS conflict (Tested on Synology). Set it only for a [second relay on the same host](FAQ#can-one-relay-share-several-printers) or as a last resort for a [conflict loop](Troubleshooting#host-name-conflict-keeps-repeating). | `nas-airprint` |
| `AVAHI_INTERFACES` | `auto` | `auto`, `all`, or comma-separated interface names | `auto` (also used when the value is empty): advertise only on the interface holding the default route. This avoids Docker/VM bridges and mDNS repeaters, which make Avahi hear its own announcements and loop on `Host name conflict`. If no default route is found, the relay logs a warning and advertises on all interfaces. `all`: every interface. A list sets Avahi's `allow-interfaces`. The `[lpar] ready:` line ends with `mDNS container on <iface>`; if that is not your LAN interface (for example the default route goes through a VPN such as `wg0` or `tailscale0`, or a second NIC), name the LAN interface here. | `eth0` (`ovs_eth0` or `ovs_bond0` on Synology with Open vSwitch) |
| `AVAHI_DENY_INTERFACES` | empty | Comma-separated interface names (letters, digits, `_ . @ : -`) | Never advertise on these (Avahi `deny-interfaces`). | `docker0` |
| `AVAHI_IPV6` | `true` | boolean | Also publish over IPv6. Set `false` if IPv6 causes trouble on your network. | `false` |

## Diagnostics and housekeeping

| Variable | Default | Allowed values | What it does | Example |
| --- | --- | --- | --- | --- |
| `LOG_LEVEL` | `warn` | `none`, `emerg`, `alert`, `crit`, `error`, `warn`, `notice`, `info`, `debug`, `debug2` | cupsd's `LogLevel`. The cupsd log goes to the container log. Use `info` or `debug` while troubleshooting. | `debug` |
| `PRUNE_QUEUES` | `false` | boolean | Deletes every CUPS queue except `QUEUE_NAME` at start, for example after a rename. When `false`, extra queues are kept, aren't advertised, and trigger a warning. | `true` |
| `LPAR_IMAGE_TAG` | `latest` | An image tag | **`compose.yaml` only** (the container never sees it). Picks the image tag to run. `latest` always gets the weekly security rebuilds (and `X`, from 1.0.0 on). `X.Y` is rebuilt weekly only while it is the newest release line and freezes once X.(Y+1).0 is out. `X.Y.Z` never changes; `X.Y.Z-rYYYYMMDD` pins one rebuild. Update tools that follow SemVer (Renovate, Diun, What's Up Docker) may treat `-rYYYYMMDD` tags as pre-releases that sort *before* `X.Y.Z`; to pin exactly, pin by digest (`@sha256:…`) instead. | `latest` |

## Volumes

| Path in container | Holds | Why it matters |
| --- | --- | --- |
| `/etc/cups` | Queue definition (`printers.conf`), installed PPD, the relay's driver fingerprint (`/etc/cups/lpar/`), and, with admin enabled, cupsd's self-signed TLS certificate (`/etc/cups/ssl/`) | Keeps the queue and its UUID stable across upgrades. A named volume or an *empty* bind mount both work, because the relay seeds it on first start. |
| `/var/spool/cups` | Jobs that haven't printed yet, plus job history | Jobs waiting for a switched-off printer survive restarts and re-creation. |
| `/ppd` (optional, read-only) | Your vendor PPD | Mount it, for example `./ppd:/ppd:ro`, then set `PPD_FILE=/ppd/<file>.ppd`. |

`compose.yaml` uses two named volumes, `cups-state` and `cups-spool`. On a NAS you can use bind mounts instead,
for example `/volume1/docker/legacy-printer-airprint-relay/cups:/etc/cups`.

## Ports

| Port | Protocol | Used for |
| --- | --- | --- |
| `631` (or `CUPS_PORT`) | TCP | IPP printing and the CUPS web UI |
| `5353` | UDP (multicast) | mDNS/Bonjour discovery, sent by the bundled Avahi |

The relay needs **host networking** (`network_mode: host`): mDNS multicast doesn't cross Docker's NAT bridge, so
`ports:` mappings aren't enough for discovery. macvlan/ipvlan is an Experimental alternative; see
[Networking-Host-vs-Macvlan](Networking-Host-vs-Macvlan).

## What happens on every start

The environment is authoritative. On every start the relay rewrites its configuration from it, so the edits made in
the CUPS web UI or directly in files that the table below lists don't survive a restart.

| Item | Every start | Notes |
| --- | --- | --- |
| `/etc/cups/cupsd.conf`, `/etc/cups/cups-files.conf` | **Overwritten** | Rendered from the environment (port, access rules, paper, job retention, log level). Fixed limits: at most 200 MB per job and 100 waiting jobs. |
| `/etc/papersize` | **Overwritten** | Lower-case `PAPER_SIZE` |
| Queue settings (URI, description, location, shared, `retry-job` error policy, no banners, accepting and enabled, allowed/denied users cleared, quotas off) | **Re-applied** | One `lpadmin` call |
| Template PPD (`/etc/cups/lpar/<queue>.generated.ppd`) | Re-rendered | Installed into the queue **only when it changed**, when `PAPER_SIZE`, `PPD_FILE`'s content or `PPD_MODEL` changed, when the image version changed (`PPD_MODEL` only), or when the installed copy was edited (for example "Set Default Options" in the web UI). A plain restart logs `driver unchanged, not re-uploaded`. |
| Admin user | Re-created (container file system only) | Only when a password is set |
| Avahi config and `/etc/avahi/services/lpar-<queue>.service` | **Overwritten** | Built from the live IPP attributes of the queue |
| Other queues in `/etc/cups` | Kept, with a warning | Deleted only with `PRUNE_QUEUES=true` |
| Jobs in `/var/spool/cups` | Kept | Printed when the printer is reachable |

## Related

- [Printer-Profiles](Printer-Profiles) for the values each built-in profile sets
- [Create-a-Printer-Profile](Create-a-Printer-Profile) to turn a vendor PPD into settings
- [Troubleshooting](Troubleshooting#the-container-exits-right-after-starting) for the `[lpar] ERROR:` messages and
  their fixes
