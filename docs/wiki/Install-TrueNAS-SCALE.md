# Install on TrueNAS SCALE

![Status: Expected](https://img.shields.io/badge/status-Expected-0969da) TrueNAS SCALE 24.10 (Electric Eel) and later,
which run apps on Docker. Not yet validated; reports welcome. [What the labels mean](Compatibility-List)

Values used here: printer `192.0.2.10`, TrueNAS `192.0.2.20`, queue `legacy-printer`.

## What you need

- TrueNAS SCALE **24.10 or later** with Apps configured (a pool selected for apps). Earlier, Kubernetes-based
  releases aren't covered.
- The printer's fixed IP address and protocol (usually `socket://192.0.2.10:9100`).
- TrueNAS, printer and iPhones/Macs on the same subnet/VLAN.

## The mDNS catch

TrueNAS runs its own mDNS responder (Avahi) when **Network › Global Configuration › Settings › Service
Announcement › mDNS** is ticked. Community reports say it can stop other programs from using UDP 5353, so a second
mDNS stack in a host-networked container may not be able to announce anything
([TrueNAS forum](https://forums.truenas.com/t/avahi-blocks-mdns-port/22560)). You have three options:

1. **Try host networking first**, with `AVAHI_HOSTNAME` left unset (below): the relay then shares the TrueNAS
   name, which is fine when both announce the same address (Expected; tested this way on Synology). If the relay's
   logs show `bind() failed` or `proceeding in IPv6 only mode`, or the printer never appears on your iPhone, use
   option 2 or 3. A single `Host name conflict, retrying with <name>-2` that then stays quiet is harmless. If the
   number keeps climbing (`-3`, `-4`, …), keep the default `AVAHI_INTERFACES=auto` or set the LAN interface
   (TrueNAS apps create Docker bridges), and see [Troubleshooting](Troubleshooting#host-name-conflict-keeps-repeating).
2. **Give the relay its own IP address** with macvlan; see
   [Networking: Host vs Macvlan](Networking-Host-vs-Macvlan) and the
   [macvlan example](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/examples/macvlan/compose.yaml).
   This is the cleanest fix but Experimental.
3. **Turn off TrueNAS's mDNS** (untick *mDNS* in Service Announcement). TrueNAS then no longer appears in Finder's
   sidebar, and the forum thread above reports that the change may not stick across reboots.

## Install via YAML

1. Go to **Apps › Discover Apps**, open the **⋮** menu and choose **Install via YAML**
   ([TrueNAS docs](https://apps.truenas.com/managing-apps/installing-custom-apps/)).
2. **Name:** `airprint-relay` (lowercase).
3. **Custom Config:** paste this and change the values marked `# <-`:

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
       volumes:
         - cups-state:/etc/cups
         - cups-spool:/var/spool/cups

   volumes:
     cups-state:
     cups-spool:
   ```

   This uses Docker named volumes, like the root `compose.yaml`. TrueNAS recommends bind mounts to a dataset for
   production apps; if you prefer that, create a dataset (e.g. `/mnt/tank/apps/airprint-relay` with `cups` and
   `spool` folders) and use `/mnt/tank/apps/airprint-relay/cups:/etc/cups` and
   `/mnt/tank/apps/airprint-relay/spool:/var/spool/cups` instead.
4. Save the app (the button is labelled **Save** or **Install** depending on the release). TrueNAS pulls the image
   and starts it.

## Verify

- **Apps › airprint-relay**, then the logs button in **Workloads**: `[lpar] ready: …` ending in
  `mDNS container on <your LAN interface>`, and none of `bind() failed`, `[lpar] ERROR: TCP port 631 is already in
  use`, or a climbing `Host name conflict` loop. `Detected another IPv4 mDNS stack running on this host` is
  TrueNAS's own responder and harmless if the printer is discovered.
- Open a shell in the container (the app's **Workloads** section has a shell button; or run
  `sudo docker ps` and `sudo docker exec <container> lpar-status` from the TrueNAS shell), then run `lpar-status`: the
  queue is *idle* and the mDNS section lists the printer.
- From a Mac: `dns-sd -B _ipp._tcp,_universal` lists the printer.
- `http://192.0.2.20:631/printers/legacy-printer` shows *Idle, Accepting Jobs, Shared*.
- On an iPhone: **Share › Print › Printer**.

## Update and uninstall

- **Change a setting or the version:** **Apps › airprint-relay › Edit**, change the YAML (e.g. the image tag
  `:1.2.3` to pin a release), save.
- **Update `latest`:** use the app's update/redeploy action, which pulls the image again.
- **Uninstall:** **Apps › airprint-relay › Delete**. Remove the volumes (or the dataset) as well if you want to delete
  the queue state and waiting jobs.
