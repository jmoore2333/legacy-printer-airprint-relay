# Getting help

This is a hobby project without paid support. Help is best-effort, from the maintainer and other users.

## 1. Check the documentation

The [wiki](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki) covers most questions:

- [Quick-Start](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Quick-Start) and the install
  guide for your platform (Synology, Linux, Raspberry Pi, Unraid, TrueNAS, QNAP, Proxmox, ...)
- [Troubleshooting](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Troubleshooting): the printer
  does not appear, unexpected paper sizes, jobs that do not print, conflicts with services on the host
- [Configuration-Reference](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Configuration-Reference):
  every environment variable
- [FAQ](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/FAQ)

## 2. Look at what the relay says

```sh
docker logs <container>               # [lpar] messages, CUPS errors and Avahi messages
docker exec <container> lpar-status   # queue, jobs, advertised capabilities, mDNS records
```

For more detail, set `LOG_LEVEL=debug` and re-create the container (`docker compose up -d`, or Portainer ›
Update the stack); a plain restart keeps the old environment. A configuration mistake stops the container with
an `[lpar] ERROR: …` line that names the setting.

## 3. Ask

| You have... | Go to |
| --- | --- |
| A setup question, or want to share a tip | [Discussions › Q&A](https://github.com/jmoore2333/legacy-printer-airprint-relay/discussions/categories/q-a) |
| Something that does not work as documented | [Bug report](https://github.com/jmoore2333/legacy-printer-airprint-relay/issues/new?template=bug_report.yml) |
| A printer that works (or does not) | [Printer compatibility report](https://github.com/jmoore2333/legacy-printer-airprint-relay/issues/new?template=printer_report.yml) |
| An idea | [Feature request](https://github.com/jmoore2333/legacy-printer-airprint-relay/issues/new?template=feature_request.yml) |
| A security problem | Report it privately, see [SECURITY.md](SECURITY.md) |

Include the image tag, your host platform, the printer model and the client devices, plus the logs and
`lpar-status` output. **Before posting, remove passwords and replace real IP addresses and host names** with
placeholders such as `192.0.2.10` (printer) and `192.0.2.20` (relay host).

Platforms and printers marked *Expected* or *Experimental* in the documentation have not been validated by the
maintainer, so reports from those setups are especially useful, and answers may take longer.
