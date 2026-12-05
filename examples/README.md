# Examples

Ready-to-use deployment files for the most common hosts. Every example runs the same image
(`ghcr.io/jmoore2333/legacy-printer-airprint-relay`), uses the same environment variables and keeps the same two
volumes as the root [`compose.yaml`](../compose.yaml): `/etc/cups` (queue configuration) and `/var/spool/cups`
(jobs waiting for the printer). Only the packaging differs.

| Example | Host | Status | Step-by-step guide |
| --- | --- | --- | --- |
| [`synology-portainer/`](synology-portainer/) | Synology DSM 7.2+ with Portainer (web editor stack) | **Tested** | [Install-Synology-Portainer](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Portainer) |
| [`synology-container-manager/`](synology-container-manager/) | Synology DSM 7.2+ with Container Manager (Project) | Expected | [Install-Synology-Container-Manager](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Container-Manager) |
| [`docker-run.md`](docker-run.md) | Any Linux host, plain `docker run` (no Compose) | Expected | [Install-Docker-Compose-Linux](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Docker-Compose-Linux) |
| [`raspberry-pi/`](raspberry-pi/) | Raspberry Pi OS 64-bit (arm64) | Expected | [Install-Raspberry-Pi](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Raspberry-Pi) |
| [`macvlan/`](macvlan/) | Linux host, container gets its own LAN IP address | Experimental | [Networking-Host-vs-Macvlan](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Networking-Host-vs-Macvlan) |
| [`macos-apple-container/`](macos-apple-container/) | Mac with Apple silicon, macOS 26+, Apple's `container` CLI | Experimental | [Install-macOS](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-macOS) |

For a generic Linux host with Docker Compose, use the root [`compose.yaml`](../compose.yaml) and
[`.env.example`](../.env.example) directly; see the
[Quick Start](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Quick-Start).

**Tested** means run on real hardware for printers and client devices, and exercised by the automated end-to-end
suite or on real hardware for software and platform behaviour. **Expected** means
it should work by design but has not been validated yet (reports welcome). **Experimental** means there are known
caveats, it needs extra setup, or it has not been validated.

All settings are described in the
[Configuration Reference](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Configuration-Reference).
The examples use addresses from the documentation range: printer `192.0.2.10`, relay host `192.0.2.20`. Replace them
with your own.
