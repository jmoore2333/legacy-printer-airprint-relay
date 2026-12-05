# Install on Unraid

![Status: Expected](https://img.shields.io/badge/status-Expected-0969da) Should work by design; not yet validated on
Unraid. Reports welcome. [What the labels mean](Compatibility-List)

Values used here: printer `192.0.2.10`, Unraid server `192.0.2.20` (named `Tower`), queue `legacy-printer`.

## What you need

- Unraid with the Docker service enabled (**Settings › Docker**) on an x86_64 server.
- The printer's fixed IP address and protocol (usually `socket://192.0.2.10:9100`).
- The server, printer and iPhones/Macs on the same subnet/VLAN.

## Preflight

Open a terminal (**>_** in the top bar) and check:

```sh
ss -tlnp | grep ':631 '     # must print nothing
ss -ulnp | grep ':5353 '    # Unraid's own avahi-daemon usually shows up here
```

Unraid runs its own Avahi (Bonjour) for SMB and macOS discovery. Keep it. With host networking the relay's Avahi
runs next to it and, with `AVAHI_HOSTNAME` left unset, announces the same name (`tower.local` by default) with the
same address. That is not an mDNS conflict, so no extra setting is needed (Expected; tested this way on Synology).

## Option A: Docker tab template (no plugins)

1. Go to **Docker › Add Container** and switch to **Advanced View** if you want to see all fields.
2. Fill in:
   - **Name:** `airprint-relay`
   - **Repository:** `ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest`
   - **Network Type:** `Host`
3. Use **Add another Path, Port, Variable, Label or Device** to add each item:

   | Config Type | Name / Key | Value / Container path | Host path |
   | --- | --- | --- | --- |
   | Variable | `PRINTER_URI` | `socket://192.0.2.10:9100` | |
   | Variable | `PRINTER_PROFILE` | `generic-postscript` | |
   | Variable | `PAPER_SIZE` | `Letter` | |
   | Variable | `DUPLEX` | `false` | |
   | Variable | `AIRPRINT_NAME` | `Legacy Printer` | |
   | Path | `/etc/cups` | container path `/etc/cups` | `/mnt/user/appdata/legacy-printer-airprint-relay/cups` |
   | Path | `/var/spool/cups` | container path `/var/spool/cups` | `/mnt/user/appdata/legacy-printer-airprint-relay/spool` |

   Any other setting from the [Configuration Reference](Configuration-Reference) is added the same way.
   Recommended: in **Extra Parameters** (Advanced View), drop the Linux capabilities the relay doesn't need, as the
   compose files do. Repeat `--cap-add` once per capability (Docker rejects a comma-separated list):
   `--cap-drop ALL --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER --cap-add SETUID --cap-add SETGID --cap-add KILL --cap-add NET_BIND_SERVICE --security-opt no-new-privileges:true`
4. Select **Apply**. Unraid pulls the image and starts the container.

## Option B: Compose

If you use the community **Docker Compose Manager** plugin, create a stack with the repository's
[`compose.yaml`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/compose.yaml) and put the
settings in the stack's `.env` (from [`.env.example`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/.env.example));
leave `AVAHI_HOSTNAME=` empty. Then follow the [Linux guide](Install-Docker-Compose-Linux).

## Verify

- **Docker** tab: click the container icon › **Logs**. Look for `[lpar] ready: …` and make sure there is no
  climbing `Host name conflict` loop (`-3`, `-4`, …; a single `-2` right after start is harmless) and no
  `[lpar] ERROR: TCP port 631 is already in use`. The `ready:` line ends with
  `mDNS container on <iface>`: that should be the LAN interface (usually `br0` or `bond0` on Unraid, `eth0` without
  a bridge).
- Container icon › **Console**, then run `lpar-status`: the queue is *idle*, `media-supported` shows your paper size,
  and the mDNS section lists the printer.
- From a Mac: `dns-sd -B _ipp._tcp,_universal` lists the printer.
- `http://192.0.2.20:631/printers/legacy-printer` shows *Idle, Accepting Jobs, Shared*.
- On an iPhone: **Share › Print › Printer**.

## Unraid-specific notes

- **Keep host networking.** A custom `br0` network with its own IP also works (that is macvlan/ipvlan, see
  [Networking: Host vs Macvlan](Networking-Host-vs-Macvlan)). Since Unraid 6.12, Unraid recommends **ipvlan** for
  custom Docker networks because macvlan on a bridge can cause kernel call traces
  ([6.12.4 release notes](https://docs.unraid.net/unraid-os/release-notes/6.12.4/)). With a custom network the
  server itself can't reach the container unless **Host access to custom networks** is enabled.
- **Many Docker networks.** Unraid hosts often run many containers with their own bridge networks. The default
  `AVAHI_INTERFACES=auto` announces only on the interface holding the default route; with `AVAHI_INTERFACES=all`,
  Avahi can hear itself through the bridges and loop on `Host name conflict, retrying with tower-2`,
  `-3`, … (see [Troubleshooting](Troubleshooting#host-name-conflict-keeps-repeating)). If `auto` picks the wrong
  interface, set `AVAHI_INTERFACES=br0` (or your LAN interface). A log line
  `Detected another IPv4 mDNS stack running on this host` is Unraid's own Avahi and is harmless.
- **appdata on the array.** If `/mnt/user/appdata` lives on spinning disks, the queue state is tiny but jobs are
  spooled there; a cache pool is preferable.

## Update and uninstall

- **Update:** on the Docker tab use **Check for Updates**, then **apply update** for the container. To pin a
  release, change the repository tag to a version such as `:1.2.3`.
- **Uninstall:** container icon › **Remove** (tick *also remove image* if offered), then delete
  `/mnt/user/appdata/legacy-printer-airprint-relay` to remove the queue state and waiting jobs.
