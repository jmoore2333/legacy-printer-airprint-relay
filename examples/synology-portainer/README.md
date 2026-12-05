# Synology DSM + Portainer

**Status: Tested** on Synology DSM 7.4 (x86_64) with Portainer. ARM (arm64) models are Expected.

[`compose.yaml`](compose.yaml) is a Portainer **web editor** stack. It is the root `compose.yaml` with Synology notes
and a commented bind-mount variant under `/volume1/docker/legacy-printer-airprint-relay`.

The full, step-by-step guide (preflight checks for DSM's own CUPS and Bonjour, deploy, verify, migrate, update,
uninstall) is on the wiki:
[Install on Synology with Portainer](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Portainer).

## In short

1. Over SSH, make sure nothing on the NAS already listens on TCP 631:
   `sudo netstat -tlnp | grep ':631 '` must print nothing. If DSM's own CUPS shows up, stop and disable it
   (`sudo synosystemctl stop cupsd`, then the same for `cups-lpd` and `cups-service-handler`, and
   `sudo synosystemctl disable …` for all three), or choose another `CUPS_PORT`.
2. In Portainer, open **Stacks › Add stack**, name it `lpar`, choose **Web editor** and paste `compose.yaml`.
3. Under **Environment variables**, add:

   | Name | Example value | Required? |
   | --- | --- | --- |
   | `PRINTER_URI` | `socket://192.0.2.10:9100` | Yes |
   | `PRINTER_PROFILE` | `generic-postscript` or `xerox-docuprint-n17` | No (default `generic-postscript`) |
   | `PAPER_SIZE` | `Letter` or `A4` | No (default `Letter`) |
   | `DUPLEX` | `true` or `false` | No (default from the profile) |
   | `AIRPRINT_NAME` | `Office Laser` | No (default `Legacy Printer`) |

   Leave `AVAHI_HOSTNAME` out: the relay then shares the NAS name with DSM's Bonjour, which is tested and works.

4. Select **Deploy the stack**, then open the container's logs and wait for `[lpar] ready: …`.

Volumes default to Docker named volumes (`lpar_cups-state`, `lpar_cups-spool`), so there is nothing to create on the
NAS. If you prefer folders you can see in File Station, use the commented bind-mount lines in `compose.yaml` and
create the folders first.
