# Install on Synology with Portainer

![Status: Tested](https://img.shields.io/badge/status-Tested-2ea44f) Synology DSM 7.4 (x86_64) with Portainer.
ARM (arm64) Synology models are **Expected**. [What the labels mean](Compatibility-List)

This is the main installation guide. It takes about 15 minutes and is written to be followed step by step. You'll
check that the NAS is ready, deploy the relay as a Portainer stack, verify it, and then add the printer on your
iPhone, iPad and Mac.

Throughout this page:

| Placeholder | Example used here | Replace with |
| --- | --- | --- |
| Printer IP address | `192.0.2.10` | Your printer's fixed IP address |
| NAS IP address | `192.0.2.20` | Your NAS's IP address |
| Stack name | `lpar` | Any lowercase name (the container is then `lpar-airprint-relay-1`) |
| Queue name | `legacy-printer` | Leave as is unless you set `QUEUE_NAME` |

## What you need

- A Synology NAS with **DSM 7.2 or later** and **Container Manager** installed from Package Center.
- **Portainer** (CE or BE) running on the NAS, and an admin login to it. Installing Portainer isn't covered here.
- **SSH access** to the NAS with an administrator account, for the preflight checks: **Control Panel › Terminal &
  SNMP › Enable SSH service**. You can turn SSH off again when you're done.
- The printer's **IP address**, ideally fixed by a DHCP reservation on your router, and how it accepts jobs. Most
  network printers accept raw jobs on TCP port 9100 (`socket://192.0.2.10:9100`); others use LPD
  (`lpd://192.0.2.10/queue`) or IPP (`ipp://192.0.2.10/ipp/print`).
- The NAS, the printer and your iPhones/Macs on the **same subnet/VLAN**. AirPrint discovery uses multicast DNS,
  which doesn't cross routers.

## 1. Preflight checks on the NAS

Log in over SSH (`ssh your-admin-user@192.0.2.20`) and run these checks. They change nothing.

### 1.1 CPU architecture

```sh
uname -m
```

| Output | Meaning |
| --- | --- |
| `x86_64` | Intel/AMD model. Supported (this is the Tested platform) |
| `aarch64` | 64-bit ARM model, for example DS124, DS223, DS223j or DS423. Supported (Expected) |
| anything else, e.g. `armv7l` | Not supported: the image is published for `linux/amd64` and `linux/arm64` only |

Docker pulls the right variant automatically; you don't choose it.

### 1.2 The NAS can reach the printer

```sh
ping -c 3 192.0.2.10
```

You should see three replies. If the printer is switched off right now, that's fine; just make sure the address
is right.

### 1.3 Port 631 is free

The relay serves IPP and its status pages on TCP port 631 of the NAS. DSM ships its own CUPS services (`cupsd`,
`cups-lpd`, `cups-service-handler`, used for USB printers attached to the NAS) that can occupy the same port.

```sh
sudo netstat -tlnp | grep ':631 '
```

- **No output:** the port is free. Continue with 1.4.
- **A line ending in `/cupsd`** (or any other program): something already listens on 631. Check DSM's services:

  ```sh
  sudo synosystemctl get-active-status cupsd
  sudo synosystemctl get-active-status cups-lpd
  sudo synosystemctl get-active-status cups-service-handler
  ```

Then choose **one** of these fixes:

- **A. Stop and disable DSM's CUPS** (recommended if you don't print to a USB printer plugged into the NAS):

  ```sh
  sudo synosystemctl stop cupsd
  sudo synosystemctl stop cups-lpd
  sudo synosystemctl stop cups-service-handler
  sudo synosystemctl disable cupsd
  sudo synosystemctl disable cups-lpd
  sudo synosystemctl disable cups-service-handler
  ```

  Run `sudo netstat -tlnp | grep ':631 '` again: it must now print nothing. DSM updates may re-enable these
  services, so repeat this check after every DSM update. (These are the same commands other AirPrint containers for
  DSM 7 document, e.g. [znetwork/synology-airprint](https://hub.docker.com/r/znetwork/synology-airprint).)
- **B. Keep DSM's CUPS and move the relay** to another port: in step 2, add the variable `CUPS_PORT` with a free port
  such as `8631`. iPhones and Macs learn the port from Bonjour automatically. Wherever this guide says `:631`, use
  your port instead.

> [!NOTE]
> If another program holds the port, the relay stops at start with
> `[lpar] ERROR: TCP port 631 is already in use on this host …`, and Portainer shows it restarting. Fix it with A
> or B above, then update the stack.

### 1.4 DSM's Bonjour service

DSM runs its own Bonjour responder (Avahi) when **Control Panel › File Services › Advanced › Bonjour › Enable
Bonjour service discovery** is ticked, which is common for Time Machine and Finder discovery
([Synology KB](https://kb.synology.com/en-global/DSM/help/DSM/AdminCenter/file_service_advanced_introduction?version=7)).
With host networking the relay's own Avahi announces the same host name as DSM, with the same address.

You don't need to change anything: keep DSM's Bonjour on and **leave `AVAHI_HOSTNAME` unset**. Identical records
are not a conflict in mDNS, so both responders coexist. This is tested on DSM 7.4: the log shows the harmless
`Detected another IPv4 mDNS stack` warning, then `Host name is <your NAS name>.local` and the service established.
On the same NAS, a custom `AVAHI_HOSTNAME` (`nas-airprint`) did the opposite: an endless
`Host name conflict, retrying with nas-airprint-2`, `-3`, … loop, and the printer was never announced.

A conflict loop can also come from announcing on every interface: if one of the NAS's Docker networks repeats mDNS
between networks (Home Assistant's `hassio` network does), Avahi hears its own announcements. The default
`AVAHI_INTERFACES=auto` (1.5) prevents it. See [Troubleshooting](Troubleshooting#host-name-conflict-keeps-repeating).

If you use the separate **Enable Bonjour printer broadcast** option for a USB printer on the NAS, leave it as it is;
it doesn't affect the relay.

### 1.5 Network interface (only with Open vSwitch or bonding)

By default the relay announces the printer only on the interface that holds the NAS's default route
(`AVAHI_INTERFACES=auto`), which is normally right, and only clients on that interface's subnet may print
(`ALLOWED_INTERFACES=auto`). If you use Virtual Machine Manager (which turns on Open vSwitch and renames the
interface to `ovs_eth0`, or `ovs_bond0` with link aggregation) or link aggregation alone (`bond0`), you can check
which interface has the LAN address:

```sh
ip -o -4 addr show | awk '{print $2, $4}'
```

After step 3, the end of the `[lpar] ready:` log line shows the interface the relay picked
(`mDNS container on ovs_bond0`, for example). If it isn't the LAN interface, or the printer doesn't show up on your
iPhone, set `AVAHI_INTERFACES` to that interface name (e.g. `ovs_eth0`); who may print follows it. Don't use
`AVAHI_INTERFACES=all` on a NAS with many Docker networks.

### 1.6 DSM firewall

If the DSM firewall is on (**Control Panel › Security › Firewall**), allow **TCP 631** (or your `CUPS_PORT`) and
**UDP 5353** from your LAN subnet. If the firewall is off, there's nothing to do.

## 2. Create the stack in Portainer

1. Open Portainer and select your NAS environment (usually **local**).
2. Go to **Stacks** and select **Add stack**.
3. **Name:** `lpar`
4. **Build method:** **Web editor**.
5. Paste the whole of
   [`examples/synology-portainer/compose.yaml`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/examples/synology-portainer/compose.yaml)
   into the editor. (It is the repository's root `compose.yaml` with Synology notes; either works.) Don't edit the
   values in the YAML; you set them in the next step.

### Environment variables

Scroll down to **Environment variables** and add these with **Add an environment variable** (name on the left,
value on the right). Newer Portainer versions also have an **Advanced mode** switch where you can paste them as
`NAME=value` lines, one per line.

| Name | Example value | Needed? | What it does |
| --- | --- | --- | --- |
| `PRINTER_URI` | `socket://192.0.2.10:9100` | **Required** | How the relay reaches the printer |
| `PRINTER_PROFILE` | `generic-postscript` | Optional | Printer model settings. `xerox-docuprint-n17` for a Xerox DocuPrint N17/N17b. Default `generic-postscript` |
| `PAPER_SIZE` | `Letter` | Optional | The paper in the printer: `Letter`, `Legal`, `Executive`, `A4` or `A5` (case-sensitive). The iPhone offers only this size. Default `Letter` |
| `DUPLEX` | `false` | Optional | `true` if a duplex (two-sided) unit is installed. Default comes from the profile (`generic-postscript`: false, `xerox-docuprint-n17`: true) |
| `PRINTER_INFO` | `Office Laser` | Optional | Description of the queue. Default `Legacy Printer` |
| `AIRPRINT_NAME` | `Office Laser` | Optional | Name on the iPhone/Mac print sheet. Defaults to `PRINTER_INFO` |
| `AVAHI_HOSTNAME` | *(leave unset)* | No | The relay shares the NAS name with DSM's Bonjour (see 1.4) |
| `CUPS_PORT` | `8631` | Only with fix B in 1.3 | IPP and web port |
| `CUPS_ADMIN_PASSWORD` | *(leave unset)* | Optional | Turns on the CUPS admin pages for the LAN; see [Admin pages](#optional-cups-admin-pages) |

Every other setting is in the [Configuration Reference](Configuration-Reference). Variables you don't add use their
defaults.

> [!TIP]
> For the reference printer (Xerox DocuPrint N17b with the duplex unit, Letter paper) the minimal set is
> `PRINTER_URI=socket://192.0.2.10:9100`, `PRINTER_PROFILE=xerox-docuprint-n17` and `PAPER_SIZE=Letter`.

### Deploy

Select **Deploy the stack**. Portainer pulls the image and starts the container `lpar-airprint-relay-1`.

If the deploy fails with `required variable PRINTER_URI is missing a value`, you haven't added `PRINTER_URI`.

The image is public and needs no login. If the deploy fails with `denied` or `unauthorized` while pulling it, the
NAS or Portainer may still hold an old login for `ghcr.io`, which the registry refuses: remove the `ghcr.io` entry
under **Registries** in Portainer, or run `sudo docker logout ghcr.io` over SSH, and deploy again.

## 3. Verify

Do these checks in order. Each one has an expected result.

### 3.1 The logs

In Portainer, open **Containers › lpar-airprint-relay-1 › Logs** (or over SSH: `sudo docker logs lpar-airprint-relay-1`).
Within a few seconds you should see lines like these (names and values depend on your settings):

```text
[lpar] loaded printer profile 'generic-postscript'
[lpar] no CUPS_ADMIN_PASSWORD set: remote administration disabled (configure via environment)
[lpar] queue 'legacy-printer' configured (template driver installed)
[lpar] self-check passed (media-default na_letter_8.5x11in)
[lpar] AirPrint advertisement written: 'Legacy Printer' (Color=F Duplex=F URF=V1.4,CP1,W8,PQ4,RS600,FN3)
[lpar] print access: localhost + subnets of eth0
[lpar] ready: queue 'legacy-printer' -> socket://192.0.2.10:9100, paper Letter, duplex false, port 631, mDNS container on eth0
avahi-daemon 0.8 starting up.
...
Server startup complete. Host name is diskstation.local. ...
Service "Legacy Printer" (/etc/avahi/services/lpar-legacy-printer.service) successfully established.
```

Then check for problems:

| If the log contains | It means | Fix |
| --- | --- | --- |
| `[lpar] ERROR: …` (container stops and restarts) | A setting is invalid; the message names it | Fix the variable, then **Update the stack** |
| `[lpar] ERROR: TCP port 631 is already in use on this host …` | Port 631 is taken | Go back to [1.3](#13-port-631-is-free) |
| `Host name conflict, retrying with <name>-2` once, then quiet | A brief clash at start | Nothing: the printer is announced as `<name>-2.local` and works |
| `Host name conflict` again and again (`-3`, `-4`, …), or `[lpar] WARNING: Avahi keeps renaming the host` | A custom `AVAHI_HOSTNAME`, or Avahi hearing itself through other Docker networks or an mDNS repeater | Remove `AVAHI_HOSTNAME` ([1.4](#14-dsms-bonjour-service)), and keep `AVAHI_INTERFACES=auto` or set the LAN interface ([1.5](#15-network-interface-only-with-open-vswitch-or-bonding)) |
| `Service name conflict for "<name>"` / `[lpar] WARNING: advertised as '<name> #2'` | Another device (often the old AirPrint container) advertises the same name | Stop it, then restart the relay; see [Migrating](#migrating-from-another-cupsairprint-container) |
| `*** WARNING: Detected another IPv4 mDNS stack running on this host …` | DSM's Bonjour is on | Expected with DSM Bonjour enabled; harmless if the next checks pass |

### 3.2 Health

In **Containers**, the status of `lpar-airprint-relay-1` should change to **healthy** within a minute or two. The
health check passes when the queue accepts jobs and isn't stopped, and Avahi runs and has established the AirPrint
service.

### 3.3 `lpar-status`

Open **Containers › lpar-airprint-relay-1 › Console**, choose the command `/bin/bash` (user `root`), select
**Connect**, and run:

```sh
lpar-status
```

(Over SSH: `sudo docker exec lpar-airprint-relay-1 lpar-status`.) Check that:

- **Queue** shows `printer legacy-printer is idle. enabled since …` and `device for legacy-printer:
  socket://192.0.2.10:9100`.
- **Advertised IPP attributes** shows `media-supported (keyword) = na_letter_8.5x11in` (or your `PAPER_SIZE`), and
  `sides-supported` includes `two-sided-long-edge` only if you set duplex.
- **AirPrint (mDNS) records** lists your printer name with the NAS's own name (`diskstation.local` in these
  examples) and the NAS's address.

### 3.4 The web status page

From a computer on the LAN, open `http://192.0.2.20:631/printers/legacy-printer`. You should see the CUPS page for
**Legacy Printer** (your `PRINTER_INFO`) showing *Idle, Accepting Jobs, Shared*. A different page, or "The printer or
class does not exist", means another CUPS answers on that port: go back to [1.3](#13-port-631-is-free).

### 3.5 Discovery from a Mac

In Terminal on a Mac on the same network:

```sh
dns-sd -B _ipp._tcp,_universal       # lists AirPrint printers; your printer name should appear. Ctrl-C to stop
dns-sd -L "Legacy Printer" _ipp._tcp # host diskstation.local, port 631, TXT with rp=printers/legacy-printer
ipptool -tv ipp://192.0.2.20:631/printers/legacy-printer get-printer-attributes.test | grep -E 'media-(default|ready)'
```

The last command should print `media-default (keyword) = na_letter_8.5x11in` and the same for `media-ready`.

## 4. Add the printer

### iPhone and iPad

Nothing to install. Open a document or photo, tap **Share › Print**, tap **Printer** and choose your printer name.
Under **Paper Size** only your `PAPER_SIZE` (plus any `EXTRA_PAPER_SIZES`) is offered; **Double-sided** appears if
duplex is enabled. Tap **Print**.

### Mac

Open **System Settings › Printers & Scanners › Add Printer, Scanner or Fax…**. Select your printer name in the list
(kind *Bonjour*), make sure **Use** shows **AirPrint**, and select **Add**.

If the printer doesn't appear (for example, the Mac is on another VLAN), add it by address with
[`scripts/macos/add-relay-queue.sh`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/scripts/macos/add-relay-queue.sh):

```sh
scripts/macos/add-relay-queue.sh 192.0.2.20 legacy-printer
```

Other clients (Windows, Android, Linux) are covered on [Clients](Clients).

## Migrating from another CUPS/AirPrint container

If the NAS already runs a CUPS or AirPrint container (for example `znetwork/synology-airprint`), the two can't run
side by side: both use host networking, both want port 631, and both would advertise a printer.

1. **Write down** the old container's printer address (its device URI), its paper size, and its exact Bonjour
   name: on a Mac, `dns-sd -B _ipp._tcp` lists it (for example `AirPrint <queue> @ <host>`).
2. **Stop the old container or stack** in Portainer (**Stop**, not delete, so you can roll back). If it is a
   standalone container with the restart policy `always`, set it to *never* (or run
   `sudo docker update --restart=no <old-container>`) so it doesn't come back after a reboot. Make sure port 631 is
   free again: `sudo netstat -tlnp | grep ':631 '`.
3. **Don't reuse the old configuration.** This relay builds its CUPS configuration from environment variables on
   every start. Don't mount or copy the old `/config`, `cupsd.conf`, `printers.conf` or PPD folders; an old
   `cupsd.conf` would bring back the old image's security settings. Keep the old folder only as a backup.
4. **Deploy** this stack as described above, using the old printer address for `PRINTER_URI`.
5. **On each Mac**: a Mac that added the old printer via Bonjour finds it by its Bonjour name, so setting
   `AIRPRINT_NAME` to exactly the old name keeps that printer working with no change on the Mac (the old container
   must be stopped before the relay starts, or Avahi renames the relay to `<name> #2`). Otherwise, or if that
   printer offered the wrong paper or duplex options, remove it in **Printers & Scanners** and add the new one.
   iPhones don't store printers; just pick the name.
6. **Rollback:** stop the `lpar` stack, then start the old container again.

More detail: [Migrating from synology-airprint](Migrating-from-synology-airprint).

## Change a setting

Open **Stacks › lpar › Editor**, change or add the environment variable, and select **Update the stack**. The relay
re-applies its configuration on every start; the queue and any waiting jobs are kept. After changing the paper size,
duplex or name, remove and re-add the printer on each Mac (macOS stores the capabilities when you add a printer).
iPhones pick up the change automatically.

## Update to a new version

1. Open **Stacks › lpar › Editor** and select **Update the stack**.
2. In the dialog, turn on **Re-pull image and redeploy** and confirm with **Update**.
3. Check the first line of `lpar-status` (`== legacy-printer-airprint-relay <version>`) and the logs as in step 3.

> [!NOTE]
> In Portainer 2.39.2 LTS, *Re-pull image and redeploy* doesn't pull the new image
> ([portainer#13163](https://github.com/portainer/portainer/issues/13163), fixed in 2.39.3 LTS and 2.42.0). On that
> version, first pull the image under **Images › Pull image** (`ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest`),
> then update the stack.

**Pin a version.** `latest` follows every release. To stay on a specific release, add the variable
`LPAR_IMAGE_TAG` with a version such as `1.2.3` (or `1` to follow major version 1) and update the stack.

**Roll back.** Set `LPAR_IMAGE_TAG` to the previous version and update the stack. The queue and waiting jobs live
in the volumes, which are kept.

## Optional: CUPS admin pages

Remote administration is off by default, and you don't need it: everything is configured with environment
variables, and changes made in the CUPS web interface are overwritten at the next start. The status pages at
`http://192.0.2.20:631` work without it.

If you still want the admin pages, add `CUPS_ADMIN_PASSWORD` (at least 8 characters, not a well-known default) and
optionally `CUPS_ADMIN_USER` (default `admin`), then update the stack. The admin pages are then served over HTTPS
with a self-signed certificate, `https://192.0.2.20:631/admin`, and only to your LAN. See [Security](Security).

## Uninstall

1. **Stacks › lpar › Delete this stack.** This removes the container.
2. **Volumes:** select `lpar_cups-state` and `lpar_cups-spool` and **Remove** them. This deletes the queue state and
   any jobs still waiting for the printer.
3. **Images:** remove `ghcr.io/jmoore2333/legacy-printer-airprint-relay` if you like.
4. If you disabled DSM's CUPS in step 1.3 and want it back:

   ```sh
   sudo synosystemctl enable cupsd
   sudo synosystemctl enable cups-lpd
   sudo synosystemctl enable cups-service-handler
   sudo synosystemctl start cupsd
   sudo synosystemctl start cups-lpd
   sudo synosystemctl start cups-service-handler
   ```

5. Remove the printer from your Macs in **Printers & Scanners**.

## Bind mounts instead of named volumes

The stack uses Docker named volumes, so there's nothing to prepare and the permissions CUPS needs are handled for you.
If you'd rather see the files in File Station, create the folders `docker/legacy-printer-airprint-relay/cups` and
`docker/legacy-printer-airprint-relay/spool` in File Station, then use the commented bind-mount lines in the example
`compose.yaml` instead of the two named-volume lines. Use absolute `/volume1/...` paths: Portainer CE doesn't support
relative paths in web editor stacks ([Portainer docs](https://docs.portainer.io/user/docker/stacks/add)). This variant
is Expected, not Tested.

## Troubleshooting

| Symptom | Check / fix |
| --- | --- |
| Container keeps restarting | Read the `[lpar] ERROR: …` line in the logs; it names the bad setting |
| Printer missing on iPhone | Run 3.5 from a Mac. Same subnet/VLAN? DSM firewall (1.6)? Try `AVAHI_INTERFACES` (1.5) |
| Printer appears, printing fails at once | The Mac still prints to the old container's printer (see [Migrating](#migrating-from-another-cupsairprint-container)), or wrong `QUEUE_NAME` in a manually added queue |
| Printer appears as `<name> #2` | Another device advertises the same name; stop it, then restart the relay |
| Jobs stay *waiting for printer* | Normal while the printer is off; it prints when the printer is back. If it's on, check `PRINTER_URI` |
| iPhone offers the wrong paper | Set `PAPER_SIZE`, update the stack |
| More detail needed | Add `LOG_LEVEL=info`, update the stack, reproduce, read the logs |

The general guide is [Troubleshooting](Troubleshooting); printer-off behaviour is explained in
[Printer Off and Job Retention](Printer-Off-and-Job-Retention).
