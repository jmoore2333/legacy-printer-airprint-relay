# macvlan: give the relay its own LAN IP address

**Status: Experimental.** This works by design on Linux hosts but has not been validated with real AirPrint clients.

With [`compose.yaml`](compose.yaml) the container gets its own IP address and MAC address on your LAN, as if it were
a separate small machine. That avoids every conflict with the host:

- the host's own CUPS can keep TCP 631 (Synology DSM, QNAP, desktop Linux);
- the host's own mDNS responder can keep UDP 5353 (Synology Bonjour, TrueNAS, Raspberry Pi OS), and you don't need
  `AVAHI_HOSTNAME`.

Background and the trade-offs against host networking:
[Networking: Host vs Macvlan](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Networking-Host-vs-Macvlan).

## Before you start

- **Linux only.** Docker's macvlan driver is not supported on Docker Desktop for Mac or Windows
  ([Docker docs](https://docs.docker.com/engine/network/drivers/macvlan/)).
- **Wired parent interface.** Most Wi-Fi interfaces accept only one MAC address, so macvlan on Wi-Fi usually doesn't
  work. Use ipvlan (below) in that case.
- **A free, fixed IP address.** Docker assigns the address itself, not your router's DHCP server. Pick one outside
  the DHCP pool (or reserve it on the router) so nothing else ever gets it.
- **Your switch/router must accept several MAC addresses on one port** ("promiscuous mode" in the Docker docs). Home
  networks normally do; some virtualisation hosts and cloud networks don't.
- **The host can't reach the relay by default.** This is a Linux kernel restriction for macvlan. iPhones and Macs
  can, but you can't open `http://192.0.2.30:631` *from the Docker host itself* unless you add a shim (below).

## Settings

Add these to `.env` next to the usual ones (`PRINTER_URI`, `PAPER_SIZE`, ...):

```sh
# Free address for the relay, outside the DHCP pool
RELAY_IP=192.0.2.30
# Your LAN and your router
LAN_SUBNET=192.0.2.0/24
LAN_GATEWAY=192.0.2.1
# The host's wired interface; list them with "ip -br link" (Synology: eth0, bond0 or ovs_eth0)
MACVLAN_PARENT=eth0
# Optional: the relay then answers as airprint-relay.local
RELAY_HOSTNAME=airprint-relay
```

Then:

```sh
docker compose up -d
docker compose logs -f airprint-relay   # wait for "[lpar] ready: ..."
```

Leave `AVAHI_HOSTNAME` empty: the container already has its own host name (`RELAY_HOSTNAME`). Clients on the LAN
subnet are allowed to print automatically, because the container's own subnet is the LAN.

## Optional: let the host reach the relay (shim)

Only needed if something *on the Docker host* must talk to the relay (for example a browser on that machine).
These commands are not persistent; add them to your distribution's network configuration to survive a reboot.

```sh
# 192.0.2.254 = another free address for the host's side of the shim
sudo ip link add lpar-shim link eth0 type macvlan mode bridge
sudo ip addr add 192.0.2.254/32 dev lpar-shim
sudo ip link set lpar-shim up
sudo ip route add 192.0.2.30/32 dev lpar-shim
```

## ipvlan instead of macvlan

ipvlan (L2 mode) shares the host's MAC address, so it also works where extra MAC addresses are refused, often
including Wi-Fi. Unraid recommends ipvlan for custom Docker networks since 6.12
([release notes](https://docs.unraid.net/unraid-os/release-notes/6.12.4/)). In `compose.yaml`, change the network
to:

```yaml
networks:
  lan:
    driver: ipvlan
    driver_opts:
      parent: ${MACVLAN_PARENT:-eth0}
      ipvlan_mode: l2
    ipam:
      config:
        - subnet: ${LAN_SUBNET:?Set LAN_SUBNET}
          gateway: ${LAN_GATEWAY:?Set LAN_GATEWAY}
```

The same host-access restriction applies.

## Remove

```sh
docker compose down          # add -v to also delete the queue state and waiting jobs
sudo ip link del lpar-shim   # if you created the shim
```
