# Install on a Raspberry Pi

![Status: Expected](https://img.shields.io/badge/status-Expected-0969da) Raspberry Pi OS 64-bit. The arm64 image is
tested by the automated suite, but not yet on a real Pi with AirPrint clients. Reports welcome.
[What the labels mean](Compatibility-List)

A Raspberry Pi makes a good, quiet, always-on relay. This page is the [Linux guide](Install-Docker-Compose-Linux)
with the Pi-specific parts.

Values used here: printer `192.0.2.10`, Pi `192.0.2.20`, queue `legacy-printer`.

## What you need

- A Raspberry Pi with a 64-bit CPU (Pi 3, Pi 4, Pi 5, Zero 2 W) running **Raspberry Pi OS 64-bit** (or another
  arm64 distribution). The image is published for `linux/arm64` only; there is no 32-bit (armv7) image.
- A wired connection is best. Wi-Fi works for host networking, but mDNS over Wi-Fi is less reliable.
- A fixed IP address for the printer, and ideally for the Pi.

Check the OS is 64-bit; both commands must say `arm64`/`aarch64`:

```sh
uname -m                      # aarch64
dpkg --print-architecture     # arm64 (armhf means a 32-bit OS: reinstall with the 64-bit image)
```

## 1. Install Docker

Use Docker's convenience script (or the manual steps for Debian on
[docs.docker.com](https://docs.docker.com/engine/install/debian/)):

```sh
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker "$USER"     # lets you run docker without sudo (after the next login)
docker compose version              # v2 or later (the 'docker compose' plugin, not legacy 'docker-compose' v1)
```

Log out and back in (or run `newgrp docker`) before step 3, so `docker compose up` works without `sudo`.

## 2. Preflight

```sh
ping -c 3 192.0.2.10              # the Pi reaches the printer
sudo ss -tlnp | grep ':631 '      # must print nothing (see below if cupsd shows up)
systemctl is-active avahi-daemon  # "active" on Raspberry Pi OS (that's expected)
```

**If `cupsd` holds port 631** (Raspberry Pi OS with desktop installs CUPS), disable it so that it doesn't come back
at the next boot (`cups-browsed` would start it again):

```sh
sudo systemctl disable --now cups-browsed.service 2>/dev/null || true   # not installed everywhere
sudo systemctl disable --now cups.service cups.socket cups.path
sudo systemctl mask cups.service
```

If the Pi doesn't print anything locally, `sudo apt purge cups-browsed` works too. After the next reboot, run
`sudo ss -tlnp | grep ':631 '` again: it must still print nothing, or the relay stops with
`TCP port 631 is already in use`. Raspberry Pi OS Lite has no CUPS. If you need local printing on the Pi, keep
its CUPS and set `CUPS_PORT=8631` in `.env` instead.

Raspberry Pi OS runs its own `avahi-daemon`, which announces the Pi's name (`raspberrypi.local` by default). Keep it
running (you need it for `ssh raspberrypi.local`). With host networking the relay's Avahi runs next to it and, with
`AVAHI_HOSTNAME` left empty, announces the same name with the same address. That is not an mDNS conflict, so no
extra setting is needed (Expected; tested this way on Synology).

## 3. Configure and start

```sh
mkdir -p ~/airprint-relay && cd ~/airprint-relay
curl -fsSL -o compose.yaml https://raw.githubusercontent.com/jmoore2333/legacy-printer-airprint-relay/main/examples/raspberry-pi/compose.yaml
curl -fsSL -o .env https://raw.githubusercontent.com/jmoore2333/legacy-printer-airprint-relay/main/.env.example
nano .env      # REQUIRED: PRINTER_URI; also PRINTER_PROFILE, PAPER_SIZE, DUPLEX, AIRPRINT_NAME
docker compose up -d
docker compose logs -f airprint-relay
```

The Pi [`compose.yaml`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/examples/raspberry-pi/compose.yaml)
is the standard one with Pi notes. Leave `AVAHI_HOSTNAME=` empty in `.env`.

## 4. Verify

- Logs show `[lpar] ready: …` and `Server startup complete. Host name is raspberrypi.local.` (your Pi's name), and
  no climbing `Host name conflict` loop. A line `*** WARNING: Detected another IPv4 mDNS stack running on this host …`
  is expected (that's the Pi's own Avahi) and harmless if discovery works. So is a single
  `Host name conflict, retrying with raspberrypi-2` right after start that then stays quiet.
- `docker compose ps` shows `(healthy)` after up to a minute.
- `docker compose exec airprint-relay lpar-status` shows the queue *idle* and the mDNS records.
- From a Mac: `dns-sd -B _ipp._tcp,_universal` lists the printer. From Linux: `avahi-browse -rt _ipp._tcp`.
- `http://192.0.2.20:631/printers/legacy-printer` shows *Idle, Accepting Jobs, Shared*.
- On an iPhone: **Share › Print › Printer**.

## Pi-specific gotchas

- **Interfaces.** By default the relay announces only on the interface with the default route
  (`AVAHI_INTERFACES=auto`); the end of the `[lpar] ready:` line shows which one (`mDNS container on eth0`). If the
  Pi is connected by both cable and Wi-Fi, set `AVAHI_INTERFACES=eth0` (or `wlan0`) to pick one
  ([background](https://forums.raspberrypi.com/viewtopic.php?t=267113)). If the Pi also runs Docker networks or a
  VPN, avoid `AVAHI_INTERFACES=all`: Avahi can then hear its own announcements and rename the host forever
  (`Host name conflict, retrying with raspberrypi-3`, `-4`, …); see
  [Troubleshooting](Troubleshooting#host-name-conflict-keeps-repeating).
- **Wi-Fi power saving** can make the Pi miss mDNS queries. If discovery is flaky on Wi-Fi, use a cable or turn off
  power saving: `sudo iw dev wlan0 set power_save off` (not persistent).
- **SD cards wear out.** The relay writes little (queue state and spooled jobs), but an SSD or a good card helps.
- **Advanced: use the Pi's own Avahi instead.** Set `AVAHI_MODE=off` and copy the relay's service file into the
  host's Avahi:
  `docker compose exec airprint-relay cat /etc/avahi/services/lpar-legacy-printer.service | sudo tee /etc/avahi/services/legacy-printer.service`
  (run it while `AVAHI_MODE` is still `container`, then switch it off and `docker compose up -d`). The host then
  advertises the printer under the Pi's own name. You must redo this whenever you change the name, paper size,
  duplex or queue. Expected, not tested.

## Update and uninstall

```sh
docker compose pull && docker compose up -d   # update
docker compose down                           # stop and remove (add -v to delete queue state and waiting jobs)
```

To pin a release, set `LPAR_IMAGE_TAG=1.2.3` in `.env`. More in the [Linux guide](Install-Docker-Compose-Linux).
