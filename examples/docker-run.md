# Running with plain `docker run`

**Status: Expected.** Equivalent to the root [`compose.yaml`](../compose.yaml) for hosts where you don't want
Compose. Linux only: host networking must reach your LAN (see
[Networking: Host vs Macvlan](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Networking-Host-vs-Macvlan)).

## Start

```sh
docker volume create lpar-cups-state
docker volume create lpar-cups-spool

docker run -d --name airprint-relay \
  --network host \
  --restart unless-stopped \
  --cap-drop ALL \
  --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER --cap-add SETUID \
  --cap-add SETGID --cap-add KILL --cap-add NET_BIND_SERVICE \
  --security-opt no-new-privileges:true \
  -e PRINTER_URI=socket://192.0.2.10:9100 \
  -e PRINTER_PROFILE=generic-postscript \
  -e PAPER_SIZE=Letter \
  -e AIRPRINT_NAME="Legacy Printer" \
  -v lpar-cups-state:/etc/cups \
  -v lpar-cups-spool:/var/spool/cups \
  ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
```

Add `-e NAME=value` for any other setting in the
[Configuration Reference](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Configuration-Reference).
Instead of many `-e` flags you can keep the settings in a file: copy [`.env.example`](../.env.example) to `.env`,
edit it, and replace the `-e` lines with `--env-file .env`. Docker reads that file literally: no quotes around
values, and empty values (`DUPLEX=`) mean "use the default".

## Check

```sh
docker logs airprint-relay            # wait for "[lpar] ready: queue 'legacy-printer' -> ..."
docker inspect -f '{{.State.Health.Status}}' airprint-relay   # "healthy" after up to a minute
docker exec airprint-relay lpar-status
```

From a Mac on the same network, `dns-sd -B _ipp._tcp,_universal` should list the printer name.

## Change a setting

The relay applies its configuration at every start, so re-create the container with the new value. The volumes keep
the queue state and any waiting jobs.

```sh
docker stop airprint-relay && docker rm airprint-relay
# run the same "docker run" command again with the changed -e value
```

## Update

```sh
docker pull ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
docker stop airprint-relay && docker rm airprint-relay
# run the same "docker run" command again
```

To pin a release instead of `latest`, use a version tag such as `:0.1.0` (from 1.0.0 on, `:1` follows a major
version). A pinned version gets no security rebuilds. To roll back, run the previous tag.

## Uninstall

```sh
docker rm -f airprint-relay
docker volume rm lpar-cups-state lpar-cups-spool   # deletes the queue state and any waiting jobs
docker image rm ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
```
