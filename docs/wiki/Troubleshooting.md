# Troubleshooting

Start with the two commands below, then find your symptom in the table.

```sh
docker compose logs airprint-relay        # or: docker logs <container-name>
docker compose exec airprint-relay lpar-status
```

The log shows `[lpar] …` lines from the relay, cupsd messages at `LOG_LEVEL` (default `warn`), and Avahi's
messages. `lpar-status` prints the queue, the jobs that aren't completed, the attributes the queue advertises, and
the AirPrint records visible on the network from inside the container.

## Symptom → cause → fix

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Printer doesn't appear on iPhone/Mac | No host networking, mDNS blocked (VLANs, client isolation), firewall, an Avahi host name conflict loop | [Not discovered](#the-printer-doesnt-show-up-on-iphone-or-mac) |
| Container stops seconds after starting | A setting failed validation, or the self-check failed | Read the `[lpar] ERROR:` line; see [Container exits](#the-container-exits-right-after-starting) |
| `[lpar] ERROR: TCP port 631 is already in use on this host …` | Another print server (for example DSM's own CUPS) holds port 631 | [Port 631 in use](#port-631-is-already-in-use) |
| iPhone offers A4/A5/A6 (or Letter on an A4 printer) | `PAPER_SIZE` doesn't match the paper, or the client is caching | [Wrong paper](#iphone-shows-the-wrong-paper-sizes) |
| Printer is discovered, but printing fails with `Forbidden` (or the status page gives `403 Forbidden`) | The client's subnet isn't allowed: by default only the subnets of the interfaces the printer is announced on may print | Add the client's subnet to `ALLOWED_NETWORKS`, or check `ALLOWED_INTERFACES`/`AVAHI_INTERFACES`; the log line `[lpar] print access:` shows the rule |
| Job stays "processing" and nothing prints | Printer off or unreachable, wrong IP or port | [Stuck jobs](#jobs-are-stuck-or-never-print) |
| Pages of text full of PostScript commands, or garbage characters | Driver language doesn't match the printer (PostScript vs PCL) | [Garbage output](#the-printer-prints-garbage-or-postscript-code) |
| No "Double-sided" option | `DUPLEX` not set, or the vendor PPD has no duplexer installed | [Duplex](#duplex-isnt-offered) |
| Discovered, but printing hangs or is slow on some devices | IPv6 path problems | [IPv6](#ipv6-problems) |
| `Host name conflict, retrying with <name>-2` once, right after start, then quiet | A brief clash at start | Nothing: the printer is announced as `<name>-2.local` and still works |
| The suffix keeps climbing (`<name>-2`, `-3`, `-4`, …), or `[lpar] WARNING: Avahi keeps renaming the host` | A custom `AVAHI_HOSTNAME`, or Avahi hearing its own announcements through other interfaces (Docker/VM bridges, an mDNS repeater) | [Host name conflict loop](#host-name-conflict-keeps-repeating) |
| The printer shows up as `<name> #2`; the log has `Service name conflict for "<name>"` | Another device already advertises that name, for example the old relay during a migration, or a second relay | Stop the other advertiser (or set a unique `AIRPRINT_NAME`), then restart the relay: Avahi keeps the `#2` name until it restarts |
| `Detected another IPv4 mDNS stack running on this host` | The host's own mDNS responder (DSM Bonjour, Raspberry Pi OS's avahi-daemon) also listens on 5353 | Harmless as long as the printer is discovered |
| `Record […] not fitting in legacy unicast packet, dropping` | Some device on the network sent a one-shot ("legacy unicast") mDNS query, as network scanners and some mDNS repeaters do, and the printer's records are too long for that kind of reply | Harmless as long as the printer is discovered: devices on the relay's own network ask by multicast and get the full answer |
| A Mac's existing printer stopped working after switching from another AirPrint relay | Macs that added a printer via Bonjour look it up by its Bonjour name | Set `AIRPRINT_NAME` to exactly the old name, or re-add the printer; see [Migrating-from-synology-airprint](Migrating-from-synology-airprint) |
| Container shows `(unhealthy)` | The queue rejects jobs or is stopped (paused, or the backend gave up), or the AirPrint service isn't established | Run `lpar-status`; re-create the container to reset the queue, and read the Avahi lines in the log |

## The printer doesn't show up on iPhone or Mac

Work through these in order.

1. **Host networking.** AirPrint discovery is multicast DNS, which doesn't pass Docker's bridge NAT. The relay
   needs `network_mode: host` (the default in `compose.yaml`). In Portainer, check *Network* on the container: it
   must say `host`. See [How-It-Works](How-It-Works#why-host-networking).
2. **Same network segment.** mDNS doesn't cross routers. If your phones are on a different VLAN or subnet from the
   relay, or on a guest Wi-Fi, they won't see it. Check that the access point doesn't have **client/AP isolation**
   turned on, which blocks device-to-device traffic. Fixes: enable an mDNS reflector/"Bonjour gateway" on the
   router, or use the [unicast profile](Clients#other-subnets-unicast-configuration-profile-experimental)
   (Experimental). Either way, add the phone subnet to `ALLOWED_NETWORKS`.
3. **Host firewall.** Allow **5353/udp** (mDNS) and **631/tcp** (or your `CUPS_PORT`) inbound on the relay host,
   from your LAN only (replace `192.0.2.0/24` with your subnet).
   - ufw: `sudo ufw allow from 192.0.2.0/24 to any port 631 proto tcp && sudo ufw allow from 192.0.2.0/24 to any port 5353 proto udp`
   - firewalld: `sudo firewall-cmd --permanent --add-service=mdns --add-service=ipp && sudo firewall-cmd --reload`
   - Synology: **Control Panel › Security › Firewall**, if it's enabled.
4. **The host's own Avahi/Bonjour.** Synology DSM (Bonjour in **Control Panel › File Services › Advanced**),
   TrueNAS, Unraid and Raspberry Pi OS run their own mDNS responder. Keep it running and leave `AVAHI_HOSTNAME`
   empty: the relay then announces the host's own name with the same address, and identical records are not a
   conflict in mDNS (Tested on Synology; Expected on the others). The `Detected another IPv4 mDNS stack` warning is
   harmless. If you set `AVAHI_HOSTNAME`, clear it: on Synology a custom name looped on `Host name conflict` and the
   printer was never announced.

   The default `AVAHI_INTERFACES=auto` already keeps Avahi off Docker and VM bridges: it announces only on the
   interface holding the default route. Check which one it picked at the end of the `[lpar] ready:` line
   (`mDNS container on <iface>`). Only if that is not your LAN interface, name it explicitly; see
   [Host name conflict keeps repeating](#host-name-conflict-keeps-repeating). On TrueNAS, the host's mDNS service
   can hold port 5353; see [Install-TrueNAS-SCALE](Install-TrueNAS-SCALE).
5. **Check what's on the network.** From a Mac on the same Wi-Fi:

   ```sh
   dns-sd -B _ipp._tcp                    # lists IPP printers; the relay's AIRPRINT_NAME should appear
   dns-sd -B _ipp._tcp,_universal         # the _universal subtype that iOS looks for
   dns-sd -L "Legacy Printer" _ipp._tcp   # host, port and TXT record of one service
   ```

   From Linux: `avahi-browse -rt _ipp._tcp`. From the relay itself: the last section of `lpar-status`. If the
   relay sees itself but your Mac doesn't, the problem is between them (network, firewall, isolation), not in the
   container.

## The container exits right after starting

The relay validates its configuration before starting CUPS and stops with one readable line. Find it with
`docker logs <container-name> 2>&1 | grep ERROR`.

| Message (abridged) | Fix |
| --- | --- |
| `TCP port 631 is already in use on this host …` | Another print server holds the port; see [Port 631 in use](#port-631-is-already-in-use) |
| `PRINTER_URI is required, e.g. socket://192.0.2.10:9100` | Set `PRINTER_URI` |
| `PRINTER_URI is not a URI (expected scheme://host...)` | Include the scheme: `socket://192.0.2.10:9100` |
| `PRINTER_URI options need a '/' before '?'` | Add the `/` (`socket://` only): `socket://192.0.2.10:9100/?snmp=false` |
| `PRINTER_URI has more than one '@' before the host` / `has an '@' after the host part` | An `@` is allowed in one place: after a user name and password, in front of the host. Inside a user name or password, write `@` as `%40` and `/` as `%2F` |
| `PAPER_SIZE 'letter' is not supported (use one of: Letter Legal Executive A4 A5; names are case-sensitive)` | Use the exact case: `Letter` |
| `EXTRA_PAPER_SIZES entry '…' is not supported` | Same five names, comma-separated: `Legal,Executive` |
| `unknown PRINTER_PROFILE 'x' (available: generic-postscript xerox-docuprint-n17 )` | Pick a listed profile, or leave it empty |
| `QUEUE_NAME may only contain letters, digits, '-' and '_'` | For example `office-laser` (no dots or spaces) |
| `AIRPRINT_NAME (or PRINTER_INFO, its default) must be at most 63 bytes for Bonjour` | Shorten the name (accented letters count as 2 or more bytes) |
| `bad line in profile …` | Your own profile file breaks the `KEY=VALUE` format; see [Create-a-Printer-Profile](Create-a-Printer-Profile) |
| `profile …: '…' is not a profile key` | A profile may set only `MODEL_NAME`, `MANUFACTURER`, `LANGUAGE_LEVEL`, `RESOLUTION`, `COLOR`, `DUPLEX` and `PAGE_MARGIN`. Check the spelling, and put every other setting in your environment |
| `DUPLEX must be true or false (got 'maybe')` | Any boolean: `true`/`false`, `yes`/`no`, `1`/`0` |
| `… must be a whole number (got '…')` / `CUPS_PORT out of range` / `RESOLUTION must be at least 1` / `PAGE_MARGIN … leaves no printable area` | Digits only, for example `MAX_JOB_TIME=0` or `CUPS_PORT=8631` (1–65535); a resolution above 0; a margin well under half the page |
| `LANGUAGE_LEVEL must be 2 or 3` / `LOG_LEVEL '…' is not a cupsd LogLevel` / `SELFCHECK must be 'strict' or 'warn'` | Use one of the values in the [Configuration Reference](Configuration-Reference) |
| `CUPS_ADMIN_PASSWORD must be at least 8 characters` / `is a well-known default` / `must not contain line breaks or other control characters` | Choose a real password, or leave it empty (admin off) |
| `CUPS_ADMIN_PASSWORD_FILE is not a readable file` | Check the path and that the secret or file is mounted into the container |
| `CUPS_ADMIN_USER must be a simple lowercase user name (not root)` / `is an existing system account` | Use a new name such as `admin` or `printadmin` (not `root`, `lp` or another account the image already has) |
| `ALLOWED_NETWORKS entry '…' is not an address or CIDR` / `has an invalid prefix length` / `uses a dotted netmask` / `would allow every address` | List subnets such as `192.0.2.0/24` (prefix 1–32, or 1–128 for IPv6); `/0` and dotted netmasks are refused |
| `CUPS_SERVER_ALIAS='*' is not allowed` / `bad CUPS_SERVER_ALIAS entry` | List the host names explicitly (letters, digits, `.`, `-`) |
| `AVAHI_INTERFACES '…' is not a comma-separated interface list (or auto/all)` (also `AVAHI_DENY_INTERFACES`, `ALLOWED_INTERFACES`) | Interface names such as `eth0` or `ovs_eth0`, comma-separated, or `auto`/`all` |
| `AVAHI_HOSTNAME is a bare host name without '.local'` / `must be a host name of letters, digits and '-'` | For example `nas-airprint`, or leave it empty (the usual choice). The name iPhones show is `AIRPRINT_NAME`, not this one |
| `PPD_FILE '/ppd/x.ppd' is not a readable file inside the container (did you mount it?)` | Mount the file, for example `./ppd:/ppd:ro` |
| `set only one of PPD_FILE or PPD_MODEL` | Remove one |
| `PAPER_SIZE 'A4' is not offered by this PPD (it offers: …)` (also `EXTRA_PAPER_SIZES entry '…'`) | Pick sizes the PPD offers |
| `MODEL_NAME may only contain letters, digits, spaces and . / + -` (also `MANUFACTURER`, which must not be empty) | Remove other characters, such as `&`, `_` or parentheses |
| `AVAHI_MODE must be 'container' or 'off'` | Fix the value |
| `cupsd did not start (see its messages above; often an invalid setting)` | Read the cupsd lines just above it |
| `lpadmin failed to configure queue '…'` | Read the `lpadmin` message above it; usually a malformed `PRINTER_URI` or an unusable PPD |
| `self-check failed: the queue does not advertise the configured settings` | See below |
| `could not read queue attributes for AirPrint advertisement` | cupsd stopped answering during start-up; read the messages above it and open an issue if it repeats |
| `avahi-daemon keeps exiting right after it starts` | Read Avahi's own messages just above it |

**Self-check failures.** After creating the queue, the relay asks it over IPP whether it advertises your paper
size (and, for the template driver, colour and duplex). The `ipptool` lines above the error name the expectation
that failed, for example `EXPECTED: media-default WITH-VALUE "na_letter_8.5x11in" GOT: media-default="iso_a4_210x297mm"`
(the paper), `media-ready`, `color-supported`, `sides-supported` (duplex) or `document-format-supported` (PDF).
With a vendor PPD (`PPD_FILE`/`PPD_MODEL`), the PPD may describe the printer differently. Set `SELFCHECK=warn` in
`.env` or Portainer's environment variables to let the container start anyway while you investigate (in a
hand-written YAML such as the Container Manager project, add `SELFCHECK: "warn"` under `environment:`).

## Port 631 is already in use

With host networking, the relay's cupsd needs port 631 on the host. The relay checks this before it starts
cupsd, and when something else holds the port it stops at once with:

```text
[lpar] ERROR: TCP port 631 is already in use on this host (on Synology usually DSM's own CUPS service). Stop that service or set CUPS_PORT to a free port (see docs: Troubleshooting)
```

The container exits, and with `restart: unless-stopped` Docker keeps restarting it until the port is free.

1. Find the owner on the host: `sudo ss -tlnp | grep ':631 '` (or `sudo netstat -tlnp | grep :631`).
2. On **Synology DSM**, the system's own CUPS services can hold it:

   ```sh
   sudo synosystemctl stop cupsd cups-lpd cups-service-handler
   sudo synosystemctl disable cupsd cups-lpd cups-service-handler
   ```

   DSM updates may turn them back on, so check again after an update.
3. Or move the relay to another port with `CUPS_PORT=8631`. Bonjour advertises the new port, so AirPrint clients
   follow it. Clients you add by URL (Windows, the Mac script, `.mobileconfig`) need the new port.
4. On a Linux host or Raspberry Pi with CUPS installed, disable it so it doesn't come back after a reboot
   (`cups-browsed` would start it again):

   ```sh
   sudo systemctl disable --now cups-browsed.service 2>/dev/null || true   # not installed everywhere
   sudo systemctl disable --now cups.service cups.socket cups.path
   sudo systemctl mask cups.service
   ```

## Host name conflict keeps repeating

If the log shows `Host name conflict, retrying with <name>-2`, then `-3`, `-4` and so on without end, Avahi keeps
taking records it hears for a second device with the same name. The relay warns after five renames
(`Avahi keeps renaming the host …`) and reports itself unhealthy. A single `-2` that then stays quiet is harmless.

Two causes are known, both seen on real hardware:

- **Announcing on every interface** of a host that has several Docker bridge networks, one of which repeats mDNS
  between networks (Home Assistant's `hassio` network does): Avahi then hears its own announcements. Announcing
  only on the LAN interface is stable.
- **A custom `AVAHI_HOSTNAME`** on a host that runs its own Bonjour service, such as a Synology NAS: it can loop
  even on the LAN interface alone. With `AVAHI_HOSTNAME` empty, the relay shares the host's name with that service
  and is stable.

1. Keep the default `AVAHI_INTERFACES=auto` (or remove an `AVAHI_INTERFACES=all`). It uses only the interface
   holding the default route, which is normally the LAN.
2. Check the end of the `[lpar] ready:` line: `mDNS container on <iface>`. If that is not the LAN interface (for
   example the default route goes through a VPN such as `wg0` or `tailscale0`, or a second NIC), set it yourself.
   List the host's interfaces and their addresses on the host:

   ```sh
   ip -br addr          # the LAN interface carries the host's LAN address
   ip route show default
   ```

   Typical names: `eth0`, or `ovs_eth0` / `ovs_bond0` on Synology with Open vSwitch (Virtual Machine Manager),
   `bond0` on bonded NICs, `br0` on Unraid and other hosts with a bridge.

   ```dotenv
   AVAHI_INTERFACES=ovs_bond0
   ```

3. Avoid `AVAHI_INTERFACES=all` on hosts with many Docker or VM bridges or an mDNS repeater.
4. If `AVAHI_HOSTNAME` is set, clear it (`AVAHI_HOSTNAME=`) so the relay shares the host's own name.
5. Last resort, only if the conflict persists with both defaults: try a unique `AVAHI_HOSTNAME`, or, cleaner, give
   the relay its own LAN address with [macvlan](Networking-Host-vs-Macvlan).

Avahi may also log `Detected another IPv4 mDNS stack running on this host`. That is the host's own responder (for
example DSM's Bonjour service) and is harmless as long as the printer is discovered.

## iPhone shows the wrong paper sizes

1. Set `PAPER_SIZE` to the paper actually loaded (`Letter`, `Legal`, `Executive`, `A4`, `A5`, case-sensitive), and
   leave `EXTRA_PAPER_SIZES` empty.
2. Re-create the container, then check what clients are told:

   ```sh
   ipptool -tv ipp://192.0.2.20:631/printers/legacy-printer get-printer-attributes.test \
     | grep -E 'media-(default|ready|col-ready) '
   ```

3. If the relay reports the right size but the phone doesn't, it's client caching: close the print sheet, toggle
   Wi-Fi, and on a Mac remove and re-add the printer.

The full explanation is on [Paper-Size-and-iOS](Paper-Size-and-iOS).

## Jobs are stuck or never print

Check the job's status line first:

```sh
docker compose exec airprint-relay lpstat -l -o
```

| Status message | Meaning | Fix |
| --- | --- | --- |
| `The printer may not exist or is unavailable at this time.` | Nothing answers at that address: the printer is off or asleep, or the IP is wrong | Switch the printer on and the job prints. Otherwise check the IP (give it a DHCP reservation). |
| `The printer is unreachable at this time.` | No route to the printer | Check the subnet, VLAN and cabling |
| `The printer is in use.` | The printer refused the connection: busy, warming up, or nothing listening on that port | Wait. Otherwise check the port (`9100` for raw socket) and that raw printing is enabled on the printer. |
| `Job held for 300 seconds since it could not be sent.` | The backend gave up, and `retry-job` will try again | Fix the connection. The job retries automatically. |
| `Job aborted after 5 unsuccessful attempts.` | Retries exhausted | Print again once the printer is reachable; tune `JOB_RETRY_*` |
| `Canceling stuck job after N seconds.` | `MAX_JOB_TIME` is set | Set `MAX_JOB_TIME=0` (the default) to wait indefinitely |

Test the printer connection from the relay host itself: `nc -vz 192.0.2.10 9100`.

More detail: [Printer-Off-and-Job-Retention](Printer-Off-and-Job-Retention). For a closer look, set `LOG_LEVEL=info`
(or `debug`), re-create the container, print, and read `docker logs`.

## The printer prints garbage or PostScript code

If pages come out covered in text such as `%!PS-Adobe-3.0`, or in random characters, the printer doesn't speak
the language the relay sends.

- **PostScript driver on a PCL-only printer** (the default template is PostScript). Many cheaper lasers speak only
  PCL. Use a PCL driver that ships with the image:

  ```dotenv
  PPD_MODEL=drv:///sample.drv/laserjet.ppd     # HP LaserJet PCL 4/5
  # or: drv:///sample.drv/generpcl.ppd         # Generic PCL Laser Printer
  ```

  PCL printers via `PPD_MODEL` are Expected (not yet validated). List the other drivers with
  `docker compose exec airprint-relay lpinfo -m`.
- **A PostScript error page** (for example `%%[ Error: … ]%%`), or printing stops part-way: try `LANGUAGE_LEVEL=2`
  if you set 3, and check that the printer actually has PostScript. On some models it's an optional module.
- **Vendor PPDs with their own filters** (`*cupsFilter` lines) won't work if the filter isn't in the image.
  [`scripts/profile-from-ppd.sh`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/scripts/profile-from-ppd.sh)
  tells you whether a PPD is plain PostScript; see [Create-a-Printer-Profile](Create-a-Printer-Profile).

## Duplex isn't offered

- **Template driver:** set `DUPLEX=true`. `generic-postscript` defaults to `false`, and `xerox-docuprint-n17`
  defaults to `true`. Re-create the container.
- **Vendor PPD (`PPD_FILE`) or `PPD_MODEL`:** the PPD decides. Check `sides-supported`:

  ```sh
  docker compose exec airprint-relay lpar-status | grep sides-supported
  ```

  If it lists only `one-sided`, the PPD doesn't declare an installed duplexer. Many vendor PPDs mark the duplex
  unit as an installable option that's off by default; set it to installed in your copy of the PPD.
- Then clear client caches: reopen the print sheet on iOS, and remove and re-add the printer on a Mac.

## IPv6 problems

The relay publishes IPv4 and IPv6 addresses (`AVAHI_IPV6=true`). If devices discover the printer but connecting
is slow or fails, and your IPv6 setup is unusual, publish IPv4 only:

```dotenv
AVAHI_IPV6=false
```

cupsd still listens on IPv6. If the relay host has a **global** IPv6 address, make sure port 631 isn't reachable
from the internet; see [Security](Security#ipv6).

## Diagnostic commands

| Where | Command | Shows |
| --- | --- | --- |
| Relay | `docker compose exec airprint-relay lpar-status` | Queue, waiting jobs, advertised IPP attributes, mDNS records |
| Relay | `docker compose logs --tail 100 airprint-relay` | `[lpar]` lines, cupsd errors, Avahi messages |
| Relay | `docker compose exec airprint-relay lpstat -l -o` | Waiting jobs with their status message |
| Relay | `docker compose exec airprint-relay cat /etc/cups/cupsd.conf` | The configuration rendered from your environment |
| Relay | `docker inspect --format '{{.State.Health.Status}}' <container-name>` | Health check result |
| Mac | `dns-sd -B _ipp._tcp` / `dns-sd -Z _ipp._tcp` | Bonjour IPP services / their full records |
| Mac | `ippfind` | IPP printers found by Bonjour, as URIs |
| Mac | `ipptool -tv ipp://192.0.2.20:631/printers/legacy-printer get-printer-attributes.test` | Everything the relay tells clients |
| Linux | `avahi-browse -rt _ipp._tcp` | Bonjour IPP services with TXT records |
| Host | `sudo ss -tlnp \| grep ':631 '` and `sudo ss -ulnp \| grep ':5353 '` | Who holds the IPP and mDNS ports |

Still stuck? Open an issue with the output of `lpar-status` and the relay log, with IP addresses redacted:
[Issues](https://github.com/jmoore2333/legacy-printer-airprint-relay/issues).
