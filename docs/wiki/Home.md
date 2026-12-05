# Legacy Printer AirPrint Relay

**AirPrint for legacy network printers.** legacy-printer-airprint-relay is a small Docker container (CUPS + Avahi)
that makes an older network printer show up as an AirPrint-compatible printer on iPhone, iPad and Mac.
The clients need no drivers, and nothing goes through the cloud.

Your iPhone sends the job to the relay. The relay converts it to what the printer understands (PostScript, or PCL
through a CUPS driver) and passes it to the printer over raw socket/JetDirect (port 9100), LPD or IPP.

```text
iPhone / iPad / Mac  --AirPrint (IPP + Bonjour)-->  relay container  --PostScript over port 9100-->  printer
```

## Why use it

- **Your printer still works.** Plenty of solid laser printers were built before AirPrint existed. This keeps them
  in use without a driver on every device.
- **It's configured by environment variables only.** Every start rebuilds the queue from the environment, so you
  never set anything up by hand in the CUPS web UI.
- **iOS shows the paper you actually have loaded.** That means no A4/A5/A6 on a Letter printer. See
  [Paper-Size-and-iOS](Paper-Size-and-iOS).
- **Jobs wait when the printer is off.** They print when it comes back instead of being cancelled after 3 hours.
  See [Printer-Off-and-Job-Retention](Printer-Off-and-Job-Retention).
- **Safe defaults.** It's built for your LAN only, remote administration is off, `cups-browsed` isn't included, and
  no secrets are written to the logs. See [Security](Security).
- **It's lean and multi-arch.** The image is Debian with CUPS, its filters, Ghostscript and Avahi, and no bundled
  driver packs. It's built for linux/amd64 and linux/arm64.

## Quick links

| I want to… | Go to |
| --- | --- |
| Get it running in about ten minutes | [Quick-Start](Quick-Start) |
| Install on a Synology NAS with Portainer (**Tested**) | [Install-Synology-Portainer](Install-Synology-Portainer) |
| Look up a setting | [Configuration-Reference](Configuration-Reference) |
| Fix something that doesn't work | [Troubleshooting](Troubleshooting) |
| Check whether my printer works | [Compatibility-List](Compatibility-List) |
| Replace `znetwork/synology-airprint` | [Migrating-from-synology-airprint](Migrating-from-synology-airprint) |

## Status labels

The wiki uses three labels and never claims more than has been checked:

- **Tested**: for printers and client devices (iPhone, iPad, Mac, Windows, Android), run on real hardware; for
  software and platform behaviour, exercised by the automated end-to-end suite or on real hardware.
- **Expected**: should work by design but hasn't been validated yet. Reports are welcome.
- **Experimental**: has known caveats, needs extra setup, or hasn't been validated.

## Page map

### Get started

- [Quick-Start](Quick-Start): the shortest path from zero to a test print
- [How-It-Works](How-It-Works): architecture, the startup sequence, and what gets advertised over Bonjour
- [FAQ](FAQ)

### Install

- [Install-Synology-Portainer](Install-Synology-Portainer): **Tested** (DSM 7.4, x86_64)
- [Install-Synology-Container-Manager](Install-Synology-Container-Manager): Expected
- [Install-Docker-Compose-Linux](Install-Docker-Compose-Linux): the image on linux/amd64 (CI) and linux/arm64
  (locally) is **Tested** by the e2e suite; your particular distribution is Expected
- [Install-Raspberry-Pi](Install-Raspberry-Pi): Expected (64-bit OS, arm64 image)
- [Install-Unraid](Install-Unraid): Expected
- [Install-TrueNAS-SCALE](Install-TrueNAS-SCALE): Expected
- [Install-QNAP](Install-QNAP): Expected
- [Install-Proxmox](Install-Proxmox): Expected
- [Install-macOS](Install-macOS): Experimental
- [Install-Windows](Install-Windows): Experimental
- [Networking-Host-vs-Macvlan](Networking-Host-vs-Macvlan): host networking (the default), or macvlan/ipvlan
  (Experimental)

### Configure

- [Configuration-Reference](Configuration-Reference): every variable, volume and port
- [Paper-Size-and-iOS](Paper-Size-and-iOS): why iPhones offer the wrong paper, and how to check it
- [Printer-Off-and-Job-Retention](Printer-Off-and-Job-Retention): what happens to jobs while the printer is off
- [Security](Security): the threat model, the defaults and the admin login

### Printers

- [Printer-Profiles](Printer-Profiles): the built-in profiles (`generic-postscript`, `xerox-docuprint-n17`)
- [Create-a-Printer-Profile](Create-a-Printer-Profile): add support for your printer
- [Agent-Guide-Printer-Profile](Agent-Guide-Printer-Profile): instructions for AI coding agents writing a profile
- [Compatibility-List](Compatibility-List): printers reported to work

### Use

- [Clients](Clients): iPhone/iPad, Mac, Windows, Android, Linux, and a unicast fallback for other subnets

### Help

- [Troubleshooting](Troubleshooting): symptom, cause and fix, plus diagnostic commands
- [FAQ](FAQ)

### Project

- [Migrating-from-synology-airprint](Migrating-from-synology-airprint)
- [Maintainers-Release-Gate](Maintainers-Release-Gate): the checklist the maintainer runs before each release
- [Website](https://legacyprinters.moore.nyc/) ·
  [Source code](https://github.com/jmoore2333/legacy-printer-airprint-relay) ·
  [Issues](https://github.com/jmoore2333/legacy-printer-airprint-relay/issues) ·
  [Security policy](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/SECURITY.md) ·
  [License (MIT)](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/LICENSE)

> [!NOTE]
> This project isn't affiliated with Apple, Xerox or Synology. AirPrint is a trademark of Apple Inc., Xerox and
> DocuPrint are trademarks of Xerox Corporation, and Synology is a trademark of Synology Inc. The relay is
> described as "AirPrint-compatible" because it speaks the same open protocols (IPP and DNS-SD/Bonjour).
