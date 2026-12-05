# Migrating from synology-airprint

This guide covers moving from `znetwork/synology-airprint` (source:
[znetworkx/synology-airprint](https://github.com/znetworkx/synology-airprint)) or a similar image from the same
family, such as [quadportnick/docker-cups-airprint](https://github.com/quadportnick/docker-cups-airprint) or
[chuckcharlie/cups-avahi-airprint](https://github.com/chuckcharlie/cups-avahi-airprint). The steps are written for
Synology with Portainer or Container Manager, but apply to any Docker host.

> [!NOTE]
> Those projects inspired this one. None of their code is used here: they're GPL-3.0, and this relay is a
> from-scratch MIT implementation.

## What's different

| | Typical older setup (for example `znetwork/synology-airprint`) | legacy-printer-airprint-relay |
| --- | --- | --- |
| Queue setup | Added by hand in the CUPS web UI (or a bootstrap script), then copied around | Created from environment variables on every start |
| Persistence | `/config` with copies of `printers.conf`/PPDs, synced by a watcher | `/etc/cups` and `/var/spool/cups` volumes, owned by the relay |
| Paper size on iOS | Often A4/A5/A6 on Letter printers (Debian/Ubuntu `ReadyPaperSizes` default) | Exactly `PAPER_SIZE` (see [Paper-Size-and-iOS](Paper-Size-and-iOS)) |
| Printer off for hours | Jobs cancelled after 3 h, unless `MaxJobTime` was changed (CUPS default) | Jobs wait (`MAX_JOB_TIME=0`) |
| Admin | Usually on, often with a default or example password | Off unless you set a strong password |
| Bonjour record | In older images, generated once by an `airprint-generate.py` script (`URF=none`, frozen values) | Rebuilt from the live queue every start |
| Architectures | `znetwork/synology-airprint`: amd64 only | linux/amd64 and linux/arm64 |

## Before you start

Write down what the old container is doing. Replace `old-airprint` with your container's name:

```sh
docker exec old-airprint lpstat -v          # device URI of each queue, for example socket://192.0.2.10:9100
docker exec old-airprint lpstat -p          # queue names
docker exec old-airprint lpstat -o          # jobs still waiting; let them finish or note them
```

Also note:

- the **queue name**, and the exact **Bonjour name** iPhones and Macs show. Look it up while the old container is
  still running: on a Mac, `dns-sd -B _ipp._tcp` (Ctrl-C to stop) lists it in the *Instance Name* column, for
  example `AirPrint <queue> @ <host>` for `znetwork/synology-airprint`; on Linux, `avahi-browse -rt _ipp._tcp`.
  You may want to reuse it (step 3).
- which **PPD** you used (vendor file, or a CUPS built-in)
- the **paper** you load
- whether the printer has a **duplex unit**

Jobs still waiting in the old container are **not** migrated. Let them print or cancel them first.

## Step 1: stop the old container (don't delete it yet)

Both containers use host networking and want port 631 and mDNS, so they can't run at the same time.

- Portainer: **Stacks › your old stack › Stop this stack** (or stop the container).
- Container Manager: **Container › select it › Action › Stop**, and turn off auto-restart.
- CLI: `docker stop old-airprint && docker update --restart=no old-airprint`

Keep the old container and its `/config` folder until the new relay has worked for a while. That's your rollback.

## Step 2: start fresh, without reusing the old configuration

> [!IMPORTANT]
> **Don't mount the old `/config` folder, and don't copy `cupsd.conf`, `printers.conf` or Avahi `.service` files
> into the new relay.** The relay renders its own `cupsd.conf` and builds its queue with `lpadmin` from the
> environment. Old files would either be overwritten or leave stale queues behind. Use new, empty volumes.

## Step 3: map your old settings

| Old setting (if your stack had it) | New variable | Notes |
| --- | --- | --- |
| Device URI from `lpstat -v` (or `PRINTER_URI`) | `PRINTER_URI` | Unchanged, for example `socket://192.0.2.10:9100`. `socket://` options need `/?`, for example `socket://192.0.2.10:9100/?snmp=false`. Don't carry over a short `contimeout`: it makes jobs for a switched-off printer get aborted after about (`JOB_RETRY_LIMIT` + 1) × `contimeout` plus the retry waits (about half an hour for a 60-second `contimeout`) instead of waiting up to 7 days; see [Printer-Off-and-Job-Retention](Printer-Off-and-Job-Retention). |
| Queue name (or `QUEUE_NAME`) | `QUEUE_NAME` | Letters, digits, `-`, `_` |
| Name shown on iPhone (the old Bonjour name) | `AIRPRINT_NAME` (or `PRINTER_INFO`) | Set it to **exactly** the old Bonjour name to keep existing Mac printers working with no change on the Macs (verified with `znetwork/synology-airprint`): a Mac that added the old printer via Bonjour stores a `dnssd://` address bound to that name, so it finds the relay under the same name. At most 63 bytes. See step 5. |
| `PRINTER_INFO`, `PRINTER_LOCATION` | Same names | |
| Vendor PPD (`PPD`, `PPD_PATH`, a file in `/config/ppd`) | A [profile](Printer-Profiles), or `PPD_FILE` | Try the built-in template first: for plain PostScript printers it advertises colour, duplex and paper correctly. To keep your PPD, mount it read-only and set `PPD_FILE=/ppd/<file>.ppd`. |
| `DEFAULT_MEDIA`, or `lpoptions -o media=…` | `PAPER_SIZE` | `Letter`, `Legal`, `Executive`, `A4`, `A5`. The old `lpoptions` trick never reached iPhones. |
| Duplex unit | `DUPLEX=true` | Template driver |
| `CUPSADMIN` / `CUPSPASSWORD` | `CUPS_ADMIN_USER` / `CUPS_ADMIN_PASSWORD` | Optional, and best left empty (admin off). Some older images printed the admin password to the container log, so **change any password you reused**. |
| `/config` volume | `/etc/cups` + `/var/spool/cups` volumes | New and empty |
| `/services` volume | (none) | The Bonjour service is generated automatically |

For the Xerox DocuPrint N17/N17b, `PRINTER_PROFILE=xerox-docuprint-n17` sets the model, PostScript level,
resolution and duplex.

## Step 4: deploy the relay

Follow your platform's install page, for example [Install-Synology-Portainer](Install-Synology-Portainer) or
[Quick-Start](Quick-Start), with the variables from step 3. Then check:

```sh
docker logs <new-container> 2>&1 | grep '\[lpar\]'   # ends with "[lpar] ready: ..."
docker exec <new-container> lpar-status
```

## Step 5: re-add your clients

- **iPhone/iPad:** nothing to do. iOS doesn't store printers; it discovers them each time you open the print sheet.
- **Mac, same name:** if you set `AIRPRINT_NAME` to exactly the old Bonjour name, Macs that added the old printer
  via Bonjour print to the relay with no change. Those printers keep the paper and duplex options they had when
  they were added. If those were wrong (for example A4/A5/A6 on a Letter printer, or no duplex), remove the printer
  in **System Settings › Printers & Scanners** and add the relay again.
- **Mac, new name:** remove the old printer in **System Settings › Printers & Scanners**, then add the relay. See
  [Clients](Clients#mac-tested).
- **Anything added by URL** (Windows, scripts): update the URL if the queue name or port changed.

> [!WARNING]
> Reusing the name only works if nothing else advertises it when the relay starts. If the old container is still
> running, or comes back after a reboot, Avahi renames the relay's service. The log then shows
> `Service name conflict for "<name>" …, retrying with "<name> #2"` and `[lpar] WARNING: advertised as '<name> #2'`,
> and the Macs keep looking for the old name. The relay keeps the `#2` name until it restarts, even after the old
> container stops: stop the old advertiser, then restart the relay (`docker compose restart`, or restart the
> container in Portainer).

Print a test page from an iPhone and check the paper size and duplex options.

## Rollback

1. Stop the new relay (`docker compose down` keeps its volumes, or stop the stack in Portainer).
2. Start the old container again, and turn its restart policy back on.
3. Macs whose printer you kept by reusing the name follow the old container again automatically. Re-add the
   printers on Macs where you had re-added them for the relay.

## Clean up

Once the relay has worked for a week or so, delete the old container, its image and its `/config` folder. If you
stopped DSM's own CUPS services for the old image, leave them stopped: the relay needs port 631 too, unless you set
`CUPS_PORT`.

Things you no longer need from the old setup:

- the manual "add printer" steps in the CUPS web UI
- bootstrap or `docker exec` scripts that ran `lpadmin`
- `lpoptions -o media=…`
- hand-edited Letter-only PPDs
- the AirPrint generator script and its inotify watcher
