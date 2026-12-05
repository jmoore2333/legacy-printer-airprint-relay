# Install on QNAP (Container Station 3)

![Status: Expected](https://img.shields.io/badge/status-Expected-0969da) Should work by design; not yet validated on
a QNAP NAS. Reports welcome. [What the labels mean](Compatibility-List)

Values used here: printer `192.0.2.10`, NAS `192.0.2.20`, queue `legacy-printer`.

## What you need

- A QNAP NAS (x86_64 or arm64) with **Container Station 3**.
- SSH access for the preflight checks (**Control Panel › Network & File Services › Telnet / SSH**).
- The printer's fixed IP address and protocol (usually `socket://192.0.2.10:9100`).
- NAS, printer and iPhones/Macs on the same subnet/VLAN.

## Preflight

QTS has its own printing and Bonjour services, which can collide with the relay the same way DSM's do on Synology.
Over SSH:

```sh
uname -m                         # x86_64 or aarch64
netstat -tlnp | grep ':631 '     # must print nothing
netstat -ulnp | grep ':5353 '    # QTS's own Bonjour usually shows up here
```

- **Port 631 in use:** something on the NAS already serves IPP, for example QTS's own printer service if you share a
  USB printer from the NAS. Either turn that off, or set `CUPS_PORT` (e.g. `8631`) for the relay.
- **Bonjour:** when QTS's Bonjour service is on (**Control Panel › Network & File Services › Service Discovery**), the
  NAS has its own mDNS responder. Leave it on and leave `AVAHI_HOSTNAME` unset: the relay then shares the NAS name,
  which is fine (Expected; tested this way on Synology).

## Create the application

1. Open **Container Station › Applications › Create**
   ([QNAP tutorial](https://www.qnap.com/en/how-to/tutorial/article/how-to-use-container-station-3)).
2. **Application name:** `airprint-relay`.
3. Paste this YAML and change the values marked `# <-`:

   ```yaml
   services:
     airprint-relay:
       image: ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
       network_mode: host
       restart: unless-stopped
       cap_drop: [ALL]                           # least privilege, as in the repository's compose files
       cap_add: [CHOWN, DAC_OVERRIDE, FOWNER, SETUID, SETGID, KILL, NET_BIND_SERVICE]
       security_opt: ["no-new-privileges:true"]
       environment:
         PRINTER_URI: socket://192.0.2.10:9100   # <- your printer's IP address
         PRINTER_PROFILE: generic-postscript     # <- or xerox-docuprint-n17
         PAPER_SIZE: Letter                      # <- Letter, Legal, Executive, A4 or A5
         DUPLEX: "false"                         # <- "true" if a duplex unit is installed
         AIRPRINT_NAME: Legacy Printer           # <- name shown on iPhone, iPad and Mac
         # CUPS_PORT: "8631"                     # only if QTS keeps port 631
       volumes:
         - cups-state:/etc/cups
         - cups-spool:/var/spool/cups

   volumes:
     cups-state:
     cups-spool:
   ```

4. Select **Validate YAML**, then **Create**.

> [!NOTE]
> Keep the default container runtime. Host networking isn't supported with the Kata runtime option.

## Verify

- **Container Station › Containers ›** the relay container **› Logs**: `[lpar] ready: …` ending in
  `mDNS container on <your LAN interface>`, no `[lpar] ERROR` (for example `TCP port 631 is already in use`), and no
  climbing `Host name conflict` loop (`-3`, `-4`, …; a single `-2` right after start is harmless).
- Over SSH: `docker ps` to find the container name, then `docker exec <container> lpar-status`. The queue is *idle* and
  the mDNS section lists the printer.
- From a Mac: `dns-sd -B _ipp._tcp,_universal` lists the printer.
- `http://192.0.2.20:631/printers/legacy-printer` shows *Idle, Accepting Jobs, Shared*.
- On an iPhone: **Share › Print › Printer**.

## Update and uninstall

- **Update / change settings:** edit the application's YAML in **Applications** (change a value, or pin a release with
  a tag such as `:1.2.3`) and apply. To refresh `latest`, pull the image again (for example `docker pull
  ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest` over SSH) and re-create the application.
- **Uninstall:** delete the application in **Applications**, then remove its volumes if you want to delete the queue
  state and any waiting jobs.

If QTS can't release port 631 or 5353, give the relay its own IP address instead:
[Networking: Host vs Macvlan](Networking-Host-vs-Macvlan).
