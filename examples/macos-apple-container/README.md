# macOS: Apple's `container` + Bonjour from the Mac

**Status: Experimental, untested.** Nobody has run this end to end yet. Please report what happens.

Docker Desktop on a Mac can't send multicast DNS to your LAN, so iPhones never see a relay running there. Apple's
[`container`](https://github.com/apple/container) tool has the same limitation: containers sit on a private, NATed vmnet
network on the Mac and are reachable from the LAN only through `--publish` port forwarding
([networking docs](https://github.com/apple/container/blob/main/docs/networking.md)). This example works around
that:

1. The relay runs in `container` with `AVAHI_MODE=off` (no mDNS inside the container) and its IPP port published on
   all of the Mac's addresses.
2. A launchd agent runs `dns-sd -P` so the Mac's own Bonjour announces the printer on the LAN, pointing at the Mac's
   IP address and the published port.

The whole page, with trade-offs and the simpler alternatives, is on the wiki:
[Install on macOS](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Install-macOS).

## Requirements

- A Mac with Apple silicon running macOS 26 or later (the requirement of `container` itself).
- `container` installed from its [releases page](https://github.com/apple/container/releases), then started once:

  ```sh
  container system start
  ```

- A fixed IP address for the Mac (DHCP reservation on your router). The examples use `192.0.2.20`.
- The Mac stays awake while people print.

## 1. Run the relay

macOS's own CUPS already listens on `localhost:631`, so this example uses port `8631` for the relay, both inside the
container (`CUPS_PORT`) and on the Mac. Keep the two numbers identical.

```sh
container volume create lpar-cups-state
container volume create lpar-cups-spool

container run -d --name airprint-relay \
  --publish 0.0.0.0:8631:8631 \
  -e CUPS_PORT=8631 \
  -e AVAHI_MODE=off \
  -e ALLOWED_NETWORKS=192.0.2.0/24 \
  -e PRINTER_URI=socket://192.0.2.10:9100 \
  -e PRINTER_PROFILE=generic-postscript \
  -e PAPER_SIZE=Letter \
  -e AIRPRINT_NAME="Legacy Printer" \
  -v lpar-cups-state:/etc/cups \
  -v lpar-cups-spool:/var/spool/cups \
  ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
```

`ALLOWED_NETWORKS` is your LAN subnet. It makes sure CUPS accepts jobs from phones and Macs even if the port
forwarding shows them with their real LAN addresses.

Check it:

```sh
container logs airprint-relay            # look for "[lpar] ready: ..."
container exec airprint-relay lpar-status
curl -s -o /dev/null -w '%{http_code}\n' http://192.0.2.20:8631/printers/legacy-printer   # expect 200
```

Run the `curl` line from another computer too: if it fails there but works on the Mac, the port forwarding does not
reach the LAN and this setup can't work on your Mac.

## 2. Advertise it with Bonjour

Read the values the relay actually offers:

```sh
container exec airprint-relay lpar-status | grep -E 'urf-supported|sides-supported|color-supported|media-supported'
```

Then install the launchd agent from this folder:

```sh
cp io.github.jmoore2333.lpar-advertise.plist ~/Library/LaunchAgents/
open -e ~/Library/LaunchAgents/io.github.jmoore2333.lpar-advertise.plist
```

Edit the lines marked `EDIT`:

| Value in the plist | Set it to |
| --- | --- |
| `Legacy Printer` | The name you want on the print sheet (`AIRPRINT_NAME`) |
| `8631` | The published port (`CUPS_PORT`) |
| `airprint-relay.local` | A new host name used only for this advertisement. Don't use the Mac's own name |
| `192.0.2.20` | The Mac's LAN IPv4 address |
| `rp=printers/legacy-printer` | `printers/` + your `QUEUE_NAME` |
| `URF=…` | The `urf-supported` values from `lpar-status`, comma-separated |
| `Color=F` | `T` if `color-supported = true` |
| `Duplex=F` | `T` if `sides-supported` includes `two-sided-long-edge` |

Load it:

```sh
plutil -lint ~/Library/LaunchAgents/io.github.jmoore2333.lpar-advertise.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.github.jmoore2333.lpar-advertise.plist
dns-sd -B _ipp._tcp,_universal          # the printer name should appear; Ctrl-C to stop
dns-sd -L "Legacy Printer" _ipp._tcp    # shows host, port and TXT record
```

Now print from an iPhone (**Share › Print**) or add the printer on another Mac.

After changing the plist, reload it:

```sh
launchctl bootout gui/$(id -u)/io.github.jmoore2333.lpar-advertise
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.github.jmoore2333.lpar-advertise.plist
```

## Trade-offs

- **The advertisement is static.** If you change `QUEUE_NAME`, `PAPER_SIZE`, `DUPLEX`, `COLOR` or the port, update
  the plist too. With host networking on Linux the relay does this for you.
- **No restart policy.** `container` has no `--restart` option. After a reboot run `container system start` and
  `container start airprint-relay`; if the container stops, nothing restarts it.
- **The Mac's IP must not change**, because `dns-sd -P` announces a fixed address.
- **The Mac must be awake.** A sleeping Mac can't take print jobs.
- **macOS's firewall** may ask whether to accept incoming connections for the container runtime. Allow them, or
  phones can't connect.

## Update

```sh
container image pull ghcr.io/jmoore2333/legacy-printer-airprint-relay:latest
container stop airprint-relay && container delete airprint-relay
# run the same "container run" command again; the volumes keep the queue and waiting jobs
```

## Remove

```sh
launchctl bootout gui/$(id -u)/io.github.jmoore2333.lpar-advertise
rm ~/Library/LaunchAgents/io.github.jmoore2333.lpar-advertise.plist
container stop airprint-relay && container delete airprint-relay
container volume delete lpar-cups-state lpar-cups-spool
```
