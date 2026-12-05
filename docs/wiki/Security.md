# Security

The relay is a **LAN print server**. Its defaults assume a home or small-office network where the devices that may
print are the devices on your local network.

## Threat model

| Who | What they can do (default settings) |
| --- | --- |
| Anyone on the subnets of the host's LAN interface (`ALLOWED_INTERFACES`), or in `ALLOWED_NETWORKS` | Print, see the queue and job list (status pages in the CUPS web UI, IPP queries), and cancel jobs. Job ownership is the user name the client *states* (stock CUPS behaviour, no password), so a client that knows or guesses another user's name can cancel that user's jobs. |
| The same people, trying to administer | Nothing. Adding, changing or deleting printers, pausing the queue and cancelling all jobs need an authenticated admin, and remote admin is off. |
| Devices on other networks | Nothing. cupsd refuses requests from addresses outside `localhost`, the allowed interfaces' subnets and `ALLOWED_NETWORKS`. |
| Other containers on the same host (Docker bridges, VM networks, overlay networks such as ZeroTier) | Nothing with the default `ALLOWED_INTERFACES=auto`, unless `auto` had to fall back to `all` (see below). With `ALLOWED_INTERFACES=all` (CUPS `@LOCAL`) they count as local: host networking makes every bridge and overlay subnet on the host one of "the host's own subnets". |
| Someone with access to the Docker host or Portainer | Everything. They can read the container's environment and change any setting. |

Out of scope: exposing the relay to the internet, untrusted tenants on the same LAN, and printers that need
authentication.

> [!WARNING]
> **Never port-forward 631 or put the relay behind a reverse proxy on the internet.** IPP servers exposed to the
> internet are actively scanned and attacked. If you need to print from outside, connect to your LAN with a VPN
> first.

## Defaults

| Area | Default | Where |
| --- | --- | --- |
| Who may print | `localhost` + the subnets of the interfaces the printer is announced on (`Allow @IF(<iface>)`: those listed in `AVAHI_INTERFACES`, else the one holding the default route; falls back to `@LOCAL`, all host subnets, if there is no default route or it is a point-to-point VPN interface) + `ALLOWED_NETWORKS`. The log line `[lpar] print access:` shows the rule. | `<Location />` in the rendered `cupsd.conf`; `ALLOWED_INTERFACES` |
| Remote administration | **Off**. `/admin` is reachable from `localhost` only, so administer through `docker exec` or the environment. | `CUPS_ADMIN_PASSWORD` empty |
| Credentials on the wire | Never in clear text. A request that needs authentication over plain HTTP from the network gets `426 Upgrade Required` instead of a password prompt, so passwords only travel over TLS. | `DefaultEncryption Required`, plus `Encryption Required` on `/admin` |
| Job size and count | At most 200 MB per job and 100 waiting jobs, so a client can't fill the spool volume | `MaxRequestSize`, `MaxJobsPerPrinter` |
| Status pages (web UI) | Readable from the allowed networks | `WEB_INTERFACE=true` |
| Admin operations over IPP (add/modify/delete printers, pause, cancel all) | Require a member of `@SYSTEM` (authenticated admin) | `<Policy default>` |
| Host names accepted by the web server | Only names cupsd recognises by itself (such as IP addresses, `localhost` and its own name); add others with `CUPS_SERVER_ALIAS`; `*` is rejected | DNS-rebinding protection |
| `cups-browsed` | **Not installed** | `image/Dockerfile` |
| Secrets in logs | Never. The entrypoint doesn't use shell tracing, and the password goes to `chpasswd` on stdin. | Checked by e2e `boot` |

The e2e suite checks these defaults on every build. `admin_denied` confirms that an unauthenticated LAN client can't
add a printer; `admin_tls` that `/admin` and an admin IPP operation (Pause-Printer) over plain HTTP get
`426 Upgrade Required`; `other_network` that a container on a second Docker network of the host is refused; and
`boot` checks that the logs contain neither the admin password nor shell trace output. The test relay runs with the
same reduced capabilities as the published compose files.

## Admin login (optional)

If you really want the CUPS admin pages from the LAN:

```dotenv
CUPS_ADMIN_USER=admin
CUPS_ADMIN_PASSWORD=use-a-long-random-passphrase
```

- The password must be at least 8 characters, and well-known defaults (`change-me`, `changeme`, `admin`,
  `password`, `cups`, `printer`) are rejected.
- Prefer `CUPS_ADMIN_PASSWORD_FILE` with a Docker secret. Environment variables are visible to anyone who can run
  `docker inspect` or open the container in Portainer.
- The admin pages are served **only over HTTPS**: open `https://<relay>:631/admin`. Plain `http://` gets
  `426 Upgrade Required` (a browser shows that page and then switches to `https://`). cupsd creates a
  **self-signed certificate** on first use and keeps it in `/etc/cups/ssl/` (the state volume), so the browser
  warns about it; opening the page by IP address also gives a name-mismatch warning. Accept the warning only on
  your own LAN. Printing stays plain IPP and needs no password.
- The password is checked with HTTP Basic authentication inside that TLS connection. Admin operations sent over IPP
  (pause the queue, cancel all jobs, change the printer) also require TLS before any password is accepted.
- `CUPS_ADMIN_USER` must be a new account name; names the image already uses (such as `lp`, which runs the print
  filters) are rejected.
- **The environment wins anyway.** `cupsd.conf` and the queue settings that the relay manages are rewritten on
  every start: device URI, description, location, sharing, error policy, accepting/enabled state, allowed and
  denied users, quotas, and the driver including its default options (an edited PPD is replaced). Changes made in
  the web UI therefore don't last. Leaving admin off and configuring through the environment is the recommended
  setup.

## `ALLOWED_INTERFACES` and `ALLOWED_NETWORKS`

By default (`ALLOWED_INTERFACES=auto`), only the subnets of the interfaces the printer is announced on may print:
those listed in `AVAHI_INTERFACES`, or else the host's LAN interface (the one holding the default route). With host networking, CUPS' usual `@LOCAL` rule would also admit every Docker bridge, VM
network and overlay network (ZeroTier, for example) on the host, so any container on a NAS, including
internet-facing ones, would count as a local client. `ALLOWED_INTERFACES=all` restores `@LOCAL` if you need it;
a comma-separated list such as `eth0,eth1` allows exactly those interfaces' subnets.

`auto` has to know which interface is the LAN. If the host has no default route, or the default route goes through
a point-to-point interface (a VPN tunnel such as `wg0`), it falls back to `all` and logs a warning. Set
`ALLOWED_INTERFACES` to the LAN interface in that case. The log line `[lpar] print access:` always shows the rule in
force.

Add other subnets, such as a separate Wi-Fi VLAN, as comma-separated CIDRs:

```dotenv
ALLOWED_NETWORKS=192.0.2.0/24,198.51.100.0/24
```

Entries may only contain hex digits, `.`, `:` and `/`; prefix lengths must be 1–32 (IPv4) or 1–128 (IPv6), and
`/0`, which would allow every address, is rejected. When admin is enabled, the same networks may reach `/admin`
(over HTTPS, still behind the password).

## No port forwarding, no reverse proxy

AirPrint is a local protocol. Discovery is link-local multicast, and the relay is designed for trusted LANs. There
is no configuration in which exposing port 631 to the internet is a good idea. For remote printing, use a VPN into
your network.

## IPv6

cupsd listens on IPv6 as well as IPv4, and Avahi publishes IPv6 addresses by default. Many home networks hand
out **global** IPv6 addresses, and on some routers the IPv6 firewall is permissive. If your relay host has a global
IPv6 address:

- make sure your router's IPv6 firewall blocks inbound connections (the usual default), and/or
- add a host firewall rule that allows 631/tcp only from your LAN prefixes.

`AVAHI_IPV6=false` stops *advertising* IPv6 addresses but doesn't stop cupsd listening on IPv6.

## Container privileges

- The container runs as **root** inside its namespace. cupsd needs this to bind port 631 and to start filters,
  which then run as the unprivileged `lp` user.
- **Host networking** means the container shares the host's network stack: it can bind host ports and see host
  interfaces. It doesn't use `privileged: true` or host bind mounts, apart from the volumes you choose.
- **Reduced capabilities.** The compose files drop every Linux capability and add back only what cupsd, Avahi and
  the entrypoint need, and forbid gaining new privileges:

  ```yaml
  cap_drop: [ALL]
  cap_add: [CHOWN, DAC_OVERRIDE, FOWNER, SETUID, SETGID, KILL, NET_BIND_SERVICE]
  security_opt: ["no-new-privileges:true"]
  ```

  Docker's default set includes `NET_RAW`, which with host networking would let a compromised process (cupsd
  parses network input) sniff or spoof all of the host's traffic. With `docker run`, repeat `--cap-add` once per
  capability (Docker rejects a comma-separated list):
  `--cap-drop ALL --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER --cap-add SETUID --cap-add SETGID --cap-add KILL --cap-add NET_BIND_SERVICE --security-opt no-new-privileges:true`.
  In a hand-written compose file (Container Manager, TrueNAS, QNAP, Unraid), copy the three lines above.
- Never bind-mount the host's `/var/run/dbus`. The relay runs its own private `dbus-daemon` for Avahi.

## `cups-browsed` and the 2024 CUPS vulnerabilities

In September 2024 a remote-code-execution chain in the Linux printing stack was published. Its entry point was
`cups-browsed` listening on UDP 631 and trusting any source
([CVE-2024-47176, OpenPrinting advisory](https://github.com/OpenPrinting/cups-browsed/security/advisories/GHSA-rj88-6mr5-rcw8)).
The relay doesn't need `cups-browsed`, which discovers *remote* printers, so the image removes it, and cupsd's own
browsing is off (`Browsing No`).

## Keeping the image up to date

- The image is based on `debian:trixie-slim`. Every published build starts from the current `trixie-slim` digest
  and upgrades its packages, and CI rebuilds the latest release weekly (while the repository is active; GitHub
  pauses scheduled workflows after 60 days without activity) so that Debian security updates for CUPS,
  Ghostscript and Avahi flow in.
- Update by pulling the image and re-creating the container (`docker compose pull && docker compose up -d`, or
  Portainer's re-pull and redeploy). The queue and waiting jobs live in volumes and survive.
- Choose the tag with `LPAR_IMAGE_TAG`. `latest` (and `X`, from 1.0.0 on) always receives the weekly rebuilds.
  `X.Y` (for example `0.1`) is rebuilt weekly only while it is the newest release line; once X.(Y+1).0 is out it no
  longer changes. A full version such as `0.1.0` never changes, so it **doesn't** get security rebuilds; bump it on
  purpose. See [SECURITY.md](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/SECURITY.md)
  for the supported versions.

## Reporting a vulnerability

Please **don't open a public issue** for security problems. The policy is in
[SECURITY.md](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/SECURITY.md). In short:
report privately with GitHub's **Report a vulnerability** button on the repository's *Security* tab, or e-mail
[j@moore.nyc](mailto:j@moore.nyc).
