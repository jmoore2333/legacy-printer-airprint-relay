# How It Works

The relay is one container with two daemons: **cupsd** (the CUPS print server) and **avahi-daemon** (mDNS/Bonjour).
A small POSIX shell entrypoint configures both from environment variables and then supervises them.

```mermaid
flowchart LR
    subgraph clients[Clients on the LAN]
        I[iPhone / iPad]
        M[Mac]
    end
    subgraph relay["Relay container (host network, 192.0.2.20)"]
        AV[avahi-daemon<br/>advertises _ipp._tcp]
        CU[cupsd :631<br/>queue + PPD]
        FI[CUPS filters<br/>pdftopdf, pdftops, Ghostscript]
        BE[socket backend]
    end
    P[(Legacy printer<br/>192.0.2.10:9100)]
    I & M -. mDNS UDP 5353 .-> AV
    I & M -- IPP TCP 631 --> CU
    CU --> FI --> BE -- raw TCP 9100 --> P
```

## What happens when you tap Print

```mermaid
sequenceDiagram
    autonumber
    participant D as iPhone / iPad / Mac
    participant A as Avahi (relay)
    participant C as cupsd (relay)
    participant F as CUPS filters
    participant P as Printer 192.0.2.10:9100
    D->>A: mDNS browse for _ipp._tcp and _universal._sub._ipp._tcp
    A-->>D: Service name, host and port 631, TXT record (rp, pdl, URF, ...)
    D->>C: IPP Get-Printer-Attributes on /printers/legacy-printer
    C-->>D: media-ready, media-col-ready, sides-supported, color-supported, formats
    Note over D: The print sheet shows paper, duplex and colour from these attributes
    D->>C: IPP print request with the document (PDF or Apple raster image/urf)
    C-->>D: Job accepted (job id)
    C->>F: Convert with pdftopdf then pdftops (Ghostscript) to PostScript with the PPD's setup code
    F->>P: socket backend sends the PostScript over raw TCP
    Note over C,P: Printer off? The backend keeps retrying (see Printer-Off-and-Job-Retention)
```

Some details:

- **Discovery** uses multicast DNS on UDP 5353. iOS lists a printer only if it's advertised with the
  `_universal._sub._ipp._tcp` subtype, which the relay always includes. The CUPS maintainer explains this in
  [OpenPrinting/cups#738](https://github.com/OpenPrinting/cups/issues/738).
- **Capabilities** come from IPP, not from the TXT record. iOS builds its paper list from `media-col-ready` /
  `media-ready`, and its duplex and colour options from `sides-supported` and `color-supported`. The relay makes
  these match your settings; see [Paper-Size-and-iOS](Paper-Size-and-iOS).
- **Formats**: iOS and macOS send PDF or Apple raster (`image/urf`). With the built-in PostScript driver, CUPS
  converts PDF through `pdftopdf` and `pdftops` (Ghostscript) to PostScript, then `pstops` adds the PPD's page setup
  (for example `/PageSize[612 792]` for Letter). Apple raster goes through `rastertopdf` first. With `PPD_MODEL`
  (for example PCL), the chosen driver's own filters produce the printer language instead.
- **Delivery**: the CUPS `socket` backend opens a TCP connection to the printer and streams the job. `lpd://` and
  `ipp://` URIs use the matching CUPS backends.

## Startup sequence

Every start of the container runs the same steps
([`lpar-entrypoint`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/image/rootfs/usr/local/bin/lpar-entrypoint)):

1. **Resolve configuration.** Explicit environment beats `PRINTER_PROFILE`, which beats built-in defaults. Empty
   values count as unset.
2. **Validate.** On a bad value the container exits non-zero with one `[lpar] ERROR: …` line.
3. **Prepare state.** It seeds `/etc/cups` (named volume or empty bind mount), fixes spool permissions, and writes
   `/etc/papersize`.
4. **Render `cupsd.conf` and `cups-files.conf`** from the environment: port, access rules (`ALLOWED_INTERFACES`,
   `ALLOWED_NETWORKS`), `DefaultPaperSize`, `ReadyPaperSizes`, `MaxJobTime`, `JobRetryLimit`, `JobRetryInterval`,
   `ErrorPolicy retry-job`, log level. Job state is written to disk immediately (`DirtyCleanInterval 0`), so a
   killed container doesn't lose a job that was just accepted.
5. **Admin account** (only if `CUPS_ADMIN_PASSWORD` or `_FILE` is set). It creates a user in the `lpadmin` group,
   passing the password on stdin, so it never appears in a process list or log.
6. **Check the port, then start cupsd.** If `CUPS_PORT` is already in use on the host (for example by DSM's own
   CUPS), the container exits with `TCP port 631 is already in use`. Otherwise cupsd starts in the foreground under
   `tini`, and the relay waits until it answers on its own socket. From here on every CUPS tool talks only to that
   socket, never to another print server on the host.
7. **Provision the queue** with
   [`lpar-provision`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/image/rootfs/usr/local/bin/lpar-provision).
   This is one idempotent `lpadmin` call (shared, `retry-job`, no banner pages, user lists and quotas cleared). The
   driver is the rendered template PPD, your `PPD_FILE`, or a `PPD_MODEL`, and it's re-installed only when its
   fingerprint changes or the installed copy was edited.
8. **Self-check** with
   [`lpar-selfcheck`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/image/rootfs/usr/local/bin/lpar-selfcheck).
   `ipptool` asks the queue for its attributes and checks `media-default`, `media-ready`, accepting, shared, and
   PDF support (plus colour and sides for the template). If the check fails, the container exits, unless you set
   `SELFCHECK=warn`.
9. **Advertise** (when `AVAHI_MODE=container`): write the Avahi service file from the live IPP attributes, then
   start `dbus-daemon` and `avahi-daemon` on the interfaces chosen by `AVAHI_INTERFACES` (by default only the one
   holding the default route). The relay reads Avahi's log: it notes when the service is established, warns when
   another device already uses the name (Avahi then advertises `<name> #2`), and warns when Avahi keeps renaming
   the host.
10. **Supervise.** If `avahi-daemon` dies it's restarted, and its `dbus-daemon` is started again along with it if
    that is no longer running (dbus isn't watched on its own). If Avahi keeps dying right after start, the
    container exits. If cupsd dies the container exits, so Docker's restart policy can act. The health check
    passes when the queue accepts jobs and isn't stopped, and (if enabled) Avahi runs and has established the
    AirPrint service.

A healthy start looks like this:

```text
[lpar] loaded printer profile 'xerox-docuprint-n17'
[lpar] no CUPS_ADMIN_PASSWORD set: remote administration disabled (configure via environment)
[lpar] queue 'legacy-printer' configured (template driver installed)
[lpar] self-check passed (media-default na_letter_8.5x11in)
[lpar] AirPrint advertisement written: 'Legacy Printer' (Color=F Duplex=T URF=V1.4,CP1,W8,PQ4,RS600,DM1,FN3)
[lpar] print access: localhost + subnets of eth0
[lpar] ready: queue 'legacy-printer' -> socket://192.0.2.10:9100, paper Letter, duplex true, port 631, mDNS container on eth0
...
Service "Legacy Printer" (/etc/avahi/services/lpar-legacy-printer.service) successfully established.
```

The end of the `ready:` line names the interface Avahi announces on (`mDNS container on eth0`, or
`on all interfaces`, or `mDNS off`). If it isn't your LAN interface, set `AVAHI_INTERFACES`; see
[Troubleshooting](Troubleshooting#host-name-conflict-keeps-repeating).

## Files the relay writes

| File | Written | Persisted? |
| --- | --- | --- |
| `/etc/cups/cupsd.conf`, `/etc/cups/cups-files.conf` | Every start | In the `/etc/cups` volume, but overwritten each start |
| `/etc/cups/printers.conf`, `/etc/cups/ppd/<queue>.ppd` | By `lpadmin` | Yes (`/etc/cups` volume) |
| `/etc/cups/lpar/<queue>.generated.ppd` | Every start (template driver) | Yes |
| `/etc/cups/lpar/<queue>.driver` | Driver fingerprint and the hash of the installed PPD, used to skip needless re-installs | Yes |
| `/etc/papersize` | Every start | No (container file system) |
| `/etc/avahi/avahi-daemon.conf`, `/etc/avahi/services/lpar-<queue>.service` | Every start | No |
| `/run/lpar/env` | Every start: a summary for the health check and `lpar-status` (no secrets) | No |
| `/run/lpar/mdns` | When Avahi reports on the AirPrint service: `established <name>`, `conflict-loop` or `failed …` | No |
| `/var/spool/cups/*` | By cupsd: queued jobs and history | Yes (`/var/spool/cups` volume) |

## Why host networking

AirPrint discovery is multicast DNS: clients ask "who offers `_ipp._tcp`?" on `224.0.0.251` / `ff02::fb`, UDP
5353, and printers answer on the same link. Docker's default bridge network NATs the container behind the host, and
multicast doesn't pass through it, so a `ports:` mapping can carry IPP but not discovery. With
`network_mode: host` the container's Avahi sits directly on the LAN, and the advertised address is the host's own.

The cost is that the container shares the host's ports. Port 631 must be free (DSM ships its own CUPS); `CUPS_PORT`
exists for that case. The host's own Avahi/Bonjour can share UDP 5353 with the relay, and by default both announce
the same host name with the same address. Identical records are not a conflict in mDNS (RFC 6762 §9), so that is
fine (Tested on Synology); `AVAHI_HOSTNAME` is only needed for a second relay on the same host or as a last resort.
It also sees every interface of the host, including Docker and VM bridges: announcing on all of them can make
Avahi hear its own records and rename the host forever, and CUPS would count every bridge as "local". That is why
`AVAHI_INTERFACES` and `ALLOWED_INTERFACES` default to `auto`, the interface holding the default route.
macvlan/ipvlan, which give the container its own LAN address, are covered in
[Networking-Host-vs-Macvlan](Networking-Host-vs-Macvlan) (Experimental).

## The Bonjour TXT record

The relay doesn't use `cups-browsed`, and doesn't let cupsd register with Avahi itself. Instead,
[`lpar-airprint`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/image/rootfs/usr/local/bin/lpar-airprint)
reads the queue's live IPP attributes at start-up and writes a static Avahi service file. A typical record, as
shown by `avahi-browse -rt _ipp._tcp`:

```text
"txtvers=1" "qtotal=1" "rp=printers/legacy-printer" "ty=Xerox DocuPrint N17 (AirPrint relay)"
"product=(Xerox DocuPrint N17)" "note=Office" "adminurl=http://nas.local:631/printers/legacy-printer"
"pdl=application/pdf,image/urf,application/postscript,image/jpeg,image/png,image/pwg-raster,text/plain,application/octet-stream"
"URF=V1.4,CP1,W8,PQ4,RS600,DM1,FN3" "UUID=…" "Color=F" "Duplex=T" "PaperMax=<legal-A4" "kind=document" "priority=0"
```

| Key | Meaning | Where the value comes from |
| --- | --- | --- |
| `txtvers` | TXT record version | Always `1` |
| `qtotal` | Number of queues behind this service | Always `1` (one queue per container) |
| `rp` | Resource path of the queue | `printers/<QUEUE_NAME>` |
| `ty` | Human-readable make and model | IPP `printer-make-and-model` |
| `product` | PPD product string, in parentheses | `(<MODEL_NAME>)` |
| `note` | Location | `PRINTER_LOCATION` (left out when empty) |
| `adminurl` | Web page for the printer | `http://<AVAHI_HOSTNAME or host name>.local:<CUPS_PORT>/printers/<queue>` |
| `pdl` | Accepted document formats, most important first | IPP `document-format-supported`, with PDF and URF first, kept under 255 bytes |
| `URF` | Apple raster capabilities | cupsd's `urf-supported`, for example `V1.4,CP1,W8,PQ4,RS600,DM1,FN3` (`W8` = 8-bit grey, `RS600` = 600 dpi, `DM1` = duplex) |
| `UUID` | Stable printer identity | IPP `printer-uuid`, kept in the `/etc/cups` volume |
| `Color` / `Duplex` | `T`/`F` hints for the client UI | IPP `color-supported` and `sides-supported` |
| `PaperMax` | Largest paper class | Derived from `media-supported` (`<legal-A4`, `legal-A4` or `tabloid-A3`) |
| `kind`, `priority` | Document printer, default priority | Fixed |

Subtypes: `_universal._sub._ipp._tcp` (iOS needs it) and `_print._sub._ipp._tcp`.

> [!WARNING]
> The relay never publishes `air=`. Older AirPrint generators added `air=none`, but it can break the paper and
> finishing pickers on iOS. The e2e test `mdns` fails if `air=` appears.

Most keys are defined in Apple's
[Bonjour Printing Specification](https://developer.apple.com/bonjour/printing-specification/bonjourprinting-1.2.1.pdf).
`URF` and the `_universal` subtype are AirPrint-specific. The TXT record is only a hint: clients always ask the
queue over IPP for the authoritative capabilities.

## Inside the image

- Base: `debian:trixie-slim`, pinned by digest. CUPS 2.4, cups-filters 1.28, Ghostscript, Avahi 0.8, dbus and
  tini.
- **Not included:** `cups-browsed` (it's purged deliberately), driver packs such as Gutenprint or HPLIP, and
  anything that needs the internet at runtime.
- Helper commands: `lpar-status` (a human-readable summary) and `lpar-healthcheck` (used by Docker's
  `HEALTHCHECK`).
- Source:
  [`image/`](https://github.com/jmoore2333/legacy-printer-airprint-relay/tree/main/image).
