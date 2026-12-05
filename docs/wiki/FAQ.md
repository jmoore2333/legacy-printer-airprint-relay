# FAQ

## Can one relay share several printers?

Not from one container: each container serves exactly one queue. You can run **one container per printer**, but
that's **Experimental**. With host networking, every instance needs its own:

- `QUEUE_NAME`, `AIRPRINT_NAME` and **`CUPS_PORT`** (only one cupsd can own a port)
- volumes (`/etc/cups`, `/var/spool/cups`)

Leave `AVAHI_HOSTNAME` empty on the **first** relay, as on any single relay: it then shares the host's name. Only
each **additional** relay gets its own `AVAHI_HOSTNAME` (Experimental: each container runs its own Avahi on the
same host). A separate IP per relay with macvlan is the reliable option.

```yaml
services:
  laser-upstairs:
    image: ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
    network_mode: host
    restart: unless-stopped
    environment:
      PRINTER_URI: socket://192.0.2.10:9100
      QUEUE_NAME: upstairs
      AIRPRINT_NAME: Upstairs Laser
      # first relay: AVAHI_HOSTNAME left empty, so it shares the host's name
    volumes: [upstairs-state:/etc/cups, upstairs-spool:/var/spool/cups]
  laser-office:
    image: ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
    network_mode: host
    restart: unless-stopped
    environment:
      PRINTER_URI: socket://192.0.2.11:9100
      QUEUE_NAME: office
      AIRPRINT_NAME: Office Laser
      CUPS_PORT: "8631"
      AVAHI_HOSTNAME: relay-office # additional relay: its own name
    volumes: [office-state:/etc/cups, office-spool:/var/spool/cups]
volumes: {upstairs-state: {}, upstairs-spool: {}, office-state: {}, office-spool: {}}
```

Several mDNS responders on one host can still trip over each other, and a custom `AVAHI_HOSTNAME` looped on
`Host name conflict` on a Synology NAS, so watch the logs. If they loop on `Host name conflict` (`-3`, `-4`, …),
give each relay its own IP with macvlan/ipvlan instead; that is the reliable option. See
[Networking-Host-vs-Macvlan](Networking-Host-vs-Macvlan).

## Does it work with USB printers?

No. USB printers are **out of scope**. The relay is built and tested for **network** printers (`socket://`,
`lpd://`, `ipp://`). Passing a USB device into the container isn't supported or documented. Alternatives include a
small network print server box, or sharing the printer from the computer it's plugged into.

## Why not just use cups-browsed, or let CUPS advertise itself?

`cups-browsed` discovers and adds *remote* printers. A relay doesn't need it, and it was the entry point of the
2024 CUPS remote-code-execution chain, so the image leaves it out (see [Security](Security)). The relay also doesn't
use cupsd's built-in Bonjour registration. It writes its own Avahi service from the queue's live attributes, so it
controls exactly what iOS sees: the `_universal` subtype, real `URF` values, and no `air=` key. See
[How-It-Works](How-It-Works#the-bonjour-txt-record).

## Does it need internet access?

No. Discovery, printing and conversion all happen on your LAN. The host needs internet only to pull or update the
image. Avahi's wide-area (unicast DNS) publishing is disabled.

## Does it work with Windows or Android?

That's Expected, but not validated yet. Windows can add the relay by URL with the Microsoft IPP Class Driver, and
Android discovers it through its Default Print Service or Mopria. Steps are on [Clients](Clients). Reports are
welcome.

## Does it support colour printers?

The built-in template supports colour PostScript printers with `COLOR=true`, which is **Expected**: so far only
monochrome printers have been tested. With a vendor PPD (`PPD_FILE`), the PPD decides. When `COLOR=false` (the
default), the queue advertises monochrome only, so iOS doesn't show a colour switch.

## My printer doesn't speak PostScript. Can I still use it?

Probably. For PCL lasers, set `PPD_MODEL=drv:///sample.drv/laserjet.ppd` (PCL 4/5) or another driver from
`lpinfo -m`. This is Expected. The image deliberately ships without large driver packs (Gutenprint, HPLIP), so
printers that need such drivers, or a vendor PPD with its own filter program, aren't supported. See
[Troubleshooting](Troubleshooting#the-printer-prints-garbage-or-postscript-code).

## Can I change settings in the CUPS web UI?

You can, but they won't stick. On every start the relay rewrites `cupsd.conf` and re-applies the queue settings
from the environment. Change the environment and re-create the container instead. See
[Configuration-Reference](Configuration-Reference#what-happens-on-every-start).

## Does the printer need a fixed IP address?

Yes. `PRINTER_URI` points at an address, so give the printer a DHCP reservation. The **relay host** may change
address for AirPrint clients and Macs added through Bonjour, because they find it by name. Clients added by URL
(Windows, the macOS script, `.mobileconfig`) need a stable relay address too.

## Can my phones on another VLAN or the guest Wi-Fi use it?

Not by default. Bonjour doesn't cross subnets. Enable an mDNS reflector on the router, or use the Experimental
unicast profile, and add the client subnet to `ALLOWED_NETWORKS`. See
[Clients](Clients#other-subnets-unicast-configuration-profile-experimental).

## Can I run it without host networking?

Discovery needs the container on the LAN. Bridge networking with `ports:` lets clients print to a known URL, but
iPhones won't discover the printer. macvlan/ipvlan (the container gets its own LAN IP) and `AVAHI_MODE=off`
(advertise from elsewhere) are Experimental; see [Networking-Host-vs-Macvlan](Networking-Host-vs-Macvlan).

## How do I update?

Pull the new image and re-create the container: `docker compose pull && docker compose up -d`, or Portainer's
re-pull and redeploy. The queue and any waiting jobs are kept in the volumes. `LPAR_IMAGE_TAG` picks the tag:
`latest` gets the weekly security rebuilds (and `X`, from 1.0.0 on). `X.Y` (for example `0.1`) is rebuilt weekly
only while it is the newest release line; after X.(Y+1).0 is released it no longer changes. `X.Y.Z` never changes.
To keep receiving security rebuilds, use `latest`. Each weekly rebuild also gets a dated tag
`X.Y.Z-rYYYYMMDD`; update tools that follow SemVer (Renovate, Diun, What's Up Docker) may treat those as
pre-releases that sort before `X.Y.Z`, so to pin one build exactly, pin the image by digest (`@sha256:…`).

## Is this made by Apple or Xerox?

No. It's an independent MIT-licensed project. AirPrint is a trademark of Apple Inc., and the relay is
"AirPrint-compatible" because it speaks the same open standards (IPP and DNS-SD). The Xerox DocuPrint N17b is the
maintainer's reference printer, not an endorsement.
