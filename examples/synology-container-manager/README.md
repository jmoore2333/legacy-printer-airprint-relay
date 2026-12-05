# Synology DSM + Container Manager

**Status: Expected.** Container Manager runs the same Docker engine as the Tested Portainer setup, but this exact
path has not been validated yet. Reports welcome.

Container Manager's **Project** wizard has no field for environment variables, so the values go straight into the
YAML below. It uses the same image, variables and volumes as the root [`compose.yaml`](../../compose.yaml); add any
other variable from the
[Configuration Reference](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Configuration-Reference)
to the `environment:` block.

Full guide, including the preflight checks for DSM's own CUPS (port 631) and Bonjour:
[Install on Synology with Container Manager](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-Synology-Container-Manager).

## Project YAML

In **Container Manager › Project › Create**, set:

- **Project name:** `lpar` (the container is then `lpar-airprint-relay-1`)
- **Path:** `/volume1/docker/legacy-printer-airprint-relay` (create the folder in the dialog if needed)
- **Source:** *Create docker-compose.yml*

Paste this and edit the values marked `# <-`:

```yaml
services:
  airprint-relay:
    image: ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
    network_mode: host
    restart: unless-stopped
    cap_drop: [ALL]                           # least privilege, as in the repository's compose files
    cap_add: [CHOWN, DAC_OVERRIDE, FOWNER, SETUID, SETGID, KILL, NET_BIND_SERVICE]
    security_opt: ["no-new-privileges:true"]
    environment:
      PRINTER_URI: socket://192.0.2.10:9100   # <- your printer's IP address
      PRINTER_PROFILE: generic-postscript     # <- or xerox-docuprint-n17
      PAPER_SIZE: Letter                      # <- Letter, Legal, Executive, A4 or A5
      DUPLEX: "false"                         # <- "true" if a duplex unit is installed
      AIRPRINT_NAME: Legacy Printer           # <- name shown on iPhone, iPad and Mac
      # CUPS_PORT: "8631"                     # only if you keep DSM's own CUPS on 631
      # PRINTER_LOCATION: Office
      # CUPS_ADMIN_PASSWORD: a-long-unique-password
    volumes:
      - cups-state:/etc/cups
      - cups-spool:/var/spool/cups

volumes:
  cups-state:
  cups-spool:
```

Quote `true`/`false` and numbers as shown, so YAML passes them to the container as text.

Skip the web portal settings, select **Done**, and let the wizard start the project. Then open
**Container Manager › Container**, select the relay container and open its log. It should end with
`[lpar] ready: …`.
