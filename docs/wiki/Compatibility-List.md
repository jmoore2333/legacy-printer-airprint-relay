# Compatibility List

Printers that are known, or expected, to work with the relay. The relay doesn't care about the brand: it needs a
network printer that accepts jobs over **raw socket (port 9100), LPD or IPP**, in a language a CUPS driver in the
image can produce (PostScript, or PCL via `PPD_MODEL`).

Status labels: **Tested** = run on real hardware for printers and client devices (iPhone, iPad, Mac, Windows,
Android); exercised by the automated e2e suite or on real hardware for software and platform behaviour.
**Expected** = should work by design, not yet validated. **Experimental** = known caveats, extra setup, or not
validated.

## Printers

| Printer | Connection | Configuration | Paper tested | Duplex | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Xerox DocuPrint N17b | `socket://<printer-ip>:9100` | `PRINTER_PROFILE=xerox-docuprint-n17` | Letter | Yes (optional duplex unit installed; profile sets `DUPLEX=true`) | **Tested** | The maintainer's reference printer: monochrome laser, PostScript Level 2, 600 dpi. Runs on Synology DSM 7.4 with Portainer, with iPhone and Mac clients. |
| Xerox DocuPrint N17 (without duplex unit) | `socket://<printer-ip>:9100` | `PRINTER_PROFILE=xerox-docuprint-n17`, `DUPLEX=false` | — | No | Expected | Same series; the duplex unit is optional hardware |
| Any PostScript Level 2/3 network laser | `socket://…:9100` or `lpd://…/queue` | `PRINTER_PROFILE=generic-postscript` (plus `DUPLEX`, `LANGUAGE_LEVEL` and the other overrides) | — | If installed | Expected | See [Printer-Profiles](Printer-Profiles) |
| PCL-only network lasers | `socket://…:9100` | `PPD_MODEL=drv:///sample.drv/laserjet.ppd` (PCL 4/5) | — | Depends on the driver | Expected | Not yet validated with real hardware |

Want your printer on this list, or moved from Expected to Tested? Send a report.

## Report your printer

Open a **printer report** using the issue form:
[New printer report](https://github.com/jmoore2333/legacy-printer-airprint-relay/issues/new?template=printer_report.yml).

Please include:

- **Printer:** make and model, and installed options (duplex unit, extra trays, PostScript module)
- **Connection:** URI scheme and port (`socket://…:9100`, `lpd://…/queue`, `ipp://…`). You don't need to share the
  IP address.
- **Configuration:** the profile, or `PPD_FILE`/`PPD_MODEL`, plus `PAPER_SIZE`, `DUPLEX` and `COLOR`
- **Relay version:** the first line of `lpar-status`
- **Host:** for example Synology DS920+ with DSM 7.2, Raspberry Pi 5, or Ubuntu 24.04 with Docker 27
- **What you tried, and the result:**
  - iPhone/iPad finds it and prints
  - Mac prints
  - the paper size offered is correct
  - two-sided printing works
  - a job sent while the printer was off printed later
- **Output** of `lpar-status`, which includes the advertised paper, duplex and colour attributes (redact
  addresses):

  ```sh
  docker compose exec airprint-relay lpar-status
  ```

If you wrote a profile for your printer, a pull request that adds it under `profiles/` is even better. See
[Create-a-Printer-Profile](Create-a-Printer-Profile).

## Hosts and clients

Host platforms (Synology, Unraid, TrueNAS, Raspberry Pi and others) and client devices have their own status
tables: see [Quick-Start](Quick-Start) and [Clients](Clients).
