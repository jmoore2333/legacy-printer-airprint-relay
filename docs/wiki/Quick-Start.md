# Quick Start

Get from zero to printing from an iPhone in about ten minutes on a Linux host with Docker. If your relay host is a
NAS or another platform, pick its guide from the table and come back here for the checks at the end.

## 1. Pick your host

The relay must run on an always-on machine **on the same network (subnet/VLAN) as your iPhones and Macs**, with
**host networking**, so that iPhones can discover it.

| Host | Status | Guide |
| --- | --- | --- |
| Synology DSM 7.4 (x86_64) with Portainer | **Tested**; other DSM 7.2+ versions and arm64 models Expected | [Install-Synology-Portainer](Install-Synology-Portainer) |
| Synology DSM 7.2+ with Container Manager | Expected | [Install-Synology-Container-Manager](Install-Synology-Container-Manager) |
| Linux with Docker Compose (amd64, arm64) | **Tested** (image, e2e suite); your distribution Expected | this page, or [Install-Docker-Compose-Linux](Install-Docker-Compose-Linux) |
| Raspberry Pi OS 64-bit | Expected | [Install-Raspberry-Pi](Install-Raspberry-Pi) |
| Unraid | Expected | [Install-Unraid](Install-Unraid) |
| TrueNAS SCALE 24.10+ | Expected | [Install-TrueNAS-SCALE](Install-TrueNAS-SCALE) |
| QNAP Container Station 3 | Expected | [Install-QNAP](Install-QNAP) |
| Proxmox VE (VM or LXC) | Expected | [Install-Proxmox](Install-Proxmox) |
| Mac (Docker Desktop or Apple `container`) | Experimental | [Install-macOS](Install-macOS) |
| Windows | Experimental, not recommended | [Install-Windows](Install-Windows) |

**Tested** means run on real hardware for printers and client devices (iPhone, iPad, Mac, Windows, Android), and
exercised by the automated end-to-end suite or on real hardware for software and platform behaviour. **Expected** means
it should work by design but hasn't been validated yet. **Experimental** means known caveats, extra setup, or not
validated. See [Compatibility List](Compatibility-List).

## 2. Find your printer's address

You need the printer's IP address (give it a fixed address with a DHCP reservation on your router) and how it
accepts jobs. The printer's configuration page, printed from its front panel, usually lists both.

| Printer accepts | `PRINTER_URI` |
| --- | --- |
| Raw / JetDirect / AppSocket on port 9100 (most network printers) | `socket://192.0.2.10:9100` |
| LPD / LPR | `lpd://192.0.2.10/queue` (queue name from the printer's documentation) |
| IPP | `ipp://192.0.2.10/ipp/print` (path varies by printer) |

You also need its language: most office lasers of this era speak **PostScript**, which the built-in
`generic-postscript` profile covers. For PCL-only printers see [Printer Profiles](Printer-Profiles).

## 3. Install (Linux with Docker Compose)

You need Docker Engine with Compose v2 or later. Make sure nothing else on the host uses TCP port 631
(`sudo ss -tlnp | grep ':631 '` prints nothing); see [Install-Docker-Compose-Linux](Install-Docker-Compose-Linux) if
it does.

```sh
mkdir -p ~/airprint-relay && cd ~/airprint-relay
curl -fsSLO https://raw.githubusercontent.com/jmoore2333/legacy-printer-airprint-relay/main/compose.yaml
curl -fsSL -o .env https://raw.githubusercontent.com/jmoore2333/legacy-printer-airprint-relay/main/.env.example
nano .env
```

Set at least these lines in `.env`:

```sh
PRINTER_URI=socket://192.0.2.10:9100
PRINTER_PROFILE=generic-postscript
PAPER_SIZE=Letter
DUPLEX=false
AIRPRINT_NAME=Legacy Printer
```

- `PAPER_SIZE` is the paper you load: `Letter`, `Legal`, `Executive`, `A4` or `A5` (case-sensitive). The iPhone will
  offer only that size; see [Paper Size and iOS](Paper-Size-and-iOS).
- `DUPLEX=true` only if a duplex (two-sided) unit is installed.
- Leave `AVAHI_HOSTNAME` empty, even if the host runs its own Bonjour/Avahi (most desktop distributions, Raspberry
  Pi OS): the relay then shares the host's name, which is fine.

Start it:

```sh
docker compose up -d
docker compose logs -f airprint-relay
```

Wait for a line starting with `[lpar] ready: queue 'legacy-printer' -> socket://192.0.2.10:9100`, then press Ctrl-C.
If the container stops with `[lpar] ERROR: …`, the message names the setting to fix: edit `.env` and run
`docker compose up -d` again.

## 4. Check it

```sh
docker compose ps                                # (healthy) after up to a minute
docker compose exec airprint-relay lpar-status   # queue, waiting jobs, advertised attributes, mDNS records
```

From a Mac on the same network, `dns-sd -B _ipp._tcp,_universal` should list **Legacy Printer** (your
`AIRPRINT_NAME`); press Ctrl-C to stop. In a browser, `http://192.0.2.20:631/printers/legacy-printer` (your host's
address) shows the queue as *Idle, Accepting Jobs*.

## 5. Print

- **iPhone or iPad:** open a document or photo, tap **Share › Print**, choose **Legacy Printer**, tap **Print**.
- **Mac:** **System Settings › Printers & Scanners › Add Printer, Scanner or Fax…**, select **Legacy Printer**, make
  sure **Use** shows **AirPrint**, and select **Add**.
- **Windows, Android, Linux:** see [Clients](Clients).

If the printer is switched off, the job waits and prints when it comes back; see
[Printer Off and Job Retention](Printer-Off-and-Job-Retention).

## Next steps

- Every setting: [Configuration Reference](Configuration-Reference).
- Your printer isn't a generic PostScript printer: [Printer Profiles](Printer-Profiles) and
  [Create a Printer Profile](Create-a-Printer-Profile).
- Something doesn't work: [Troubleshooting](Troubleshooting).
- Updating later: `docker compose pull && docker compose up -d`.
