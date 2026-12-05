# Install on Synology with Container Manager

![Status: Expected](https://img.shields.io/badge/status-Expected-0969da) DSM 7.2+ Container Manager
(*Project*). It runs the same Docker engine as the Tested [Portainer setup](Install-Synology-Portainer), but this
exact path hasn't been validated yet. [What the labels mean](Compatibility-List)

Use this page if you manage containers with Synology's own **Container Manager** and don't run Portainer. If you
have Portainer, follow [Install on Synology with Portainer](Install-Synology-Portainer) instead: it is the Tested,
more detailed guide.

Values used here: printer `192.0.2.10`, NAS `192.0.2.20`, project name `lpar`, queue `legacy-printer`.

## What you need

- DSM 7.2 or later with **Container Manager** installed from Package Center, on an x86_64 or arm64 model.
- SSH access with an administrator account for the preflight checks (**Control Panel › Terminal & SNMP**).
- The printer's fixed IP address and protocol (usually `socket://192.0.2.10:9100`).
- The NAS, printer and iPhones/Macs on the same subnet/VLAN.

## 1. Preflight checks

These are the same as for Portainer; the [Portainer guide](Install-Synology-Portainer#1-preflight-checks-on-the-nas)
explains each in detail.

```sh
uname -m                                  # x86_64 or aarch64 are supported; anything else is not
ping -c 3 192.0.2.10                      # the NAS reaches the printer
sudo netstat -tlnp | grep ':631 '         # must print nothing
```

- **Port 631 in use?** DSM's own CUPS is probably holding it. Stop and disable `cupsd`, `cups-lpd` and
  `cups-service-handler` with `sudo synosystemctl stop …` and `sudo synosystemctl disable …`, or plan to set
  `CUPS_PORT` (e.g. `8631`) in the YAML. Details:
  [Port 631 is free](Install-Synology-Portainer#13-port-631-is-free).
- **DSM Bonjour on?** (**Control Panel › File Services › Advanced › Bonjour**.) Keep it. The relay shares the NAS
  name with DSM's Bonjour, which works (tested on DSM 7.4), so the YAML below doesn't set `AVAHI_HOSTNAME`.
- **DSM firewall on?** Allow TCP 631 (or your `CUPS_PORT`) and UDP 5353 from the LAN.

## 2. Create the project

1. Open **Container Manager › Project › Create**.
2. **Project name:** `lpar`
3. **Path:** select or create `/volume1/docker/legacy-printer-airprint-relay`. Container Manager keeps the
   project's `docker-compose.yml` there.
4. **Source:** *Create docker-compose.yml*.
5. Paste the YAML below and change the values marked `# <-`. Container Manager has no separate field for
   environment variables, so the values go directly into the file.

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
         # CUPS_PORT: "8631"                     # only if you keep DSM's own CUPS on 631
         # PRINTER_LOCATION: Office
         # CUPS_ADMIN_PASSWORD: a-long-unique-password
       volumes:
         - cups-state:/etc/cups
         - cups-spool:/var/spool/cups

   volumes:
     cups-state:
     cups-spool:
   ```

   Keep the quotes around `"true"`/`"false"` and port numbers. Any other setting from the
   [Configuration Reference](Configuration-Reference) can be added under `environment:`. The same file is in the
   repository as
   [`examples/synology-container-manager/README.md`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/examples/synology-container-manager/README.md).

6. Select **Next**. Leave the web portal (Web Station) settings off and select **Next** again.
7. Review the summary, keep the option to start the project after creation, and select **Done**.

Container Manager pulls the image and starts the container `lpar-airprint-relay-1`.

## 3. Verify

1. **Logs:** in **Container Manager › Container**, open `lpar-airprint-relay-1` and its log. Look for
   `[lpar] self-check passed` and `[lpar] ready: queue 'legacy-printer' -> socket://192.0.2.10:9100, …`, and make sure
   there is no `[lpar] ERROR` (such as `TCP port 631 is already in use`) and no climbing `Host name conflict` loop
   (`-3`, `-4`, …). The `Detected another IPv4 mDNS stack` warning is harmless. The
   `ready:` line ends with `mDNS container on <iface>`, which should be the NAS's LAN interface (`eth0`, or
   `ovs_eth0`/`ovs_bond0` with Open vSwitch); see
   [Network interface](Install-Synology-Portainer#15-network-interface-only-with-open-vswitch-or-bonding). (Over SSH:
   `sudo docker logs lpar-airprint-relay-1`.)
2. **Health:** the container status turns *healthy* within a minute or two
   (`sudo docker inspect -f '{{.State.Health.Status}}' lpar-airprint-relay-1`).
3. **Status helper:**

   ```sh
   sudo docker exec lpar-airprint-relay-1 lpar-status
   ```

   The queue is *idle* and *enabled*, `media-supported` shows only your paper size, and the mDNS section lists your
   printer name.
4. **Web page:** `http://192.0.2.20:631/printers/legacy-printer` shows *Idle, Accepting Jobs, Shared*.
5. **From a Mac:** `dns-sd -B _ipp._tcp,_universal` lists your printer name.
6. **iPhone:** **Share › Print › Printer** shows the printer. Print a page.

Adding the printer on Macs and iPhones is described in
[Install on Synology with Portainer](Install-Synology-Portainer#4-add-the-printer) and on [Clients](Clients).

## Change a setting

Select the project `lpar`, **Action › Stop**, edit the YAML in the project's settings, save, then **Action ›
Build**. The relay re-applies its configuration at start; the volumes keep the queue and waiting jobs. Remove and
re-add the printer on your Macs after changing paper size, duplex or name.

## Update to a new version

Container Manager only shows update notices for some images, and images from `ghcr.io` usually need a manual
refresh ([community guide](https://drfrankenstein.co.uk/updating-containers-in-container-manager/)):

1. **Project › lpar › Action › Stop**, then **Action › Clean** (removes the container; the named volumes stay).
2. **Image:** delete `ghcr.io/jmoore2333/legacy-printer-airprint-relay`.
3. **Project › lpar › Action › Build**: pulls the current image and starts the project.

Over SSH the same can be done with `sudo docker pull ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest`
followed by **Stop** and **Build**.

To pin a release, change the image line to a version tag, e.g. `…/legacy-printer-airprint-relay:0.1.0` (a pinned
version gets no security rebuilds; `latest` does). To roll back, set the previous tag and build again.

> [!TIP]
> Update when no jobs are waiting for the printer. The spool volume normally survives, but there's no reason to
> risk it.

## Migrating from another AirPrint container

Stop the old container first (both use port 631 and host networking) and don't reuse its `/config` or
`cupsd.conf`. Macs that added the old printer via Bonjour keep working if you set `AIRPRINT_NAME` to the old
printer's exact Bonjour name; otherwise re-add the printer on your Macs. Step by step:
[Install on Synology with Portainer › Migrating](Install-Synology-Portainer#migrating-from-another-cupsairprint-container)
and [Migrating from synology-airprint](Migrating-from-synology-airprint).

## Uninstall

1. **Project › lpar › Action › Stop**, then **Action › Delete**.
2. **Container Manager › Volume** (if shown in your version) or over SSH:
   `sudo docker volume rm lpar_cups-state lpar_cups-spool`. This deletes the queue state and any waiting jobs.
3. **Image:** delete the relay image.
4. Re-enable DSM's CUPS if you disabled it: `sudo synosystemctl enable cupsd` and `sudo synosystemctl start cupsd`,
   and the same for `cups-lpd` and `cups-service-handler`.
