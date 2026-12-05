# Clients

Once the relay runs, devices on the same network find it by Bonjour (mDNS) under the name you set in
`AIRPRINT_NAME` (default: `PRINTER_INFO`, which defaults to `Legacy Printer`).

| Client | How | Status |
| --- | --- | --- |
| iPhone | AirPrint, no setup | **Tested** |
| iPad | AirPrint, no setup (the same steps as on an iPhone) | Expected |
| Mac | System Settings, or `scripts/macos/add-relay-queue.sh` | **Tested** |
| Windows 10/11 | Add printer by URL (Microsoft IPP Class Driver) | Expected |
| Android | Default Print Service or Mopria Print Service | Expected |
| Linux desktops | Driverless IPP (IPP Everywhere) | Expected |
| Devices on another VLAN/subnet | Unicast configuration profile (`.mobileconfig`) | Experimental |

The examples on this page use relay host `192.0.2.20`, port `631` and queue `legacy-printer`. Replace them with
your relay's address, `CUPS_PORT` and `QUEUE_NAME`.

## iPhone (Tested) and iPad (Expected)

1. Open something printable, such as a PDF, web page or photo, and tap **Share › Print**.
2. Tap **Printer** and choose your relay, for example *Legacy Printer*.
3. Check the options. You should see:
   - **Paper size:** only the sizes you configured (see [Paper-Size-and-iOS](Paper-Size-and-iOS))
   - **Double-sided:** only when `DUPLEX=true` (template) or your PPD has a duplexer
   - **No colour switch** on a monochrome printer (`COLOR=false`)
4. Tap **Print**. If the printer is off, the job waits on the relay (see
   [Printer-Off-and-Job-Retention](Printer-Off-and-Job-Retention)).

If the printer doesn't appear, see [Troubleshooting](Troubleshooting#the-printer-doesnt-show-up-on-iphone-or-mac).

## Mac (Tested)

### System Settings (recommended)

1. **System Settings › Printers & Scanners › Add Printer, Scanner or Fax…**
2. Select the relay in the list. It's found by Bonjour.
3. macOS should choose **AirPrint** under *Use*. Click **Add**.

A printer added this way follows the relay through IP address changes, because macOS resolves it by its Bonjour
name (a `dnssd://` address). The flip side: if you change `AIRPRINT_NAME`, re-add the printer. When replacing
another AirPrint relay, setting `AIRPRINT_NAME` to the old printer's exact Bonjour name keeps such Macs working;
see [Migrating-from-synology-airprint](Migrating-from-synology-airprint).

### Script (when Bonjour can't reach the Mac)

[`scripts/macos/add-relay-queue.sh`](https://github.com/jmoore2333/legacy-printer-airprint-relay/blob/main/scripts/macos/add-relay-queue.sh)
adds the relay by host name or address. It's useful when discovery is blocked, for example across VLANs. It checks
that the relay answers, then creates a driverless (`-m everywhere`) queue:

```sh
# scripts/macos/add-relay-queue.sh RELAY_HOST [QUEUE_NAME] [LOCAL_NAME]
scripts/macos/add-relay-queue.sh nas.local legacy-printer
# Non-default port:
CUPS_PORT=8631 scripts/macos/add-relay-queue.sh nas.local legacy-printer
```

The manual equivalent is:

```sh
lpadmin -p legacy-printer-relay -E -v ipp://nas.local:631/printers/legacy-printer -m everywhere
```

> [!TIP]
> Use the host name (`nas.local`) rather than the IP if you can. Don't add the same relay both ways, or you'll
> get two printers. After you change paper size, duplex or colour on the relay, **remove the printer on the Mac
> and add it again**: macOS saves the capabilities it saw when the printer was added.

## Windows (Expected)

Windows can add an IPP printer by URL using its built-in **Microsoft IPP Class Driver**:

1. **Settings › Bluetooth & devices › Printers & scanners › Add device**, then **Add manually** (shown as "The
   printer that I want isn't listed").
2. Choose **Select a shared printer by name** and enter
   `http://192.0.2.20:631/printers/legacy-printer`
3. If asked for a driver, pick **Microsoft › Microsoft IPP Class Driver**.

Use a fixed IP or a DNS name for the relay. Reports on how this behaves are welcome; see
[Compatibility-List](Compatibility-List).

## Android (Expected)

Android 8 and later include a **Default Print Service** that discovers IPP printers over mDNS. The
**Mopria Print Service** app does the same on older devices. Open a document, choose **Print**, and select the relay
from the printer list. Not yet validated; reports welcome.

## Linux (Expected)

Current desktops (GNOME, KDE) with CUPS usually discover the relay automatically as a driverless IPP printer. To
add it by hand:

```sh
sudo lpadmin -p legacy-printer-relay -E -v ipp://192.0.2.20:631/printers/legacy-printer -m everywhere
```

The relay advertises PWG raster and PDF, which driverless clients need. Not yet validated; reports welcome.

## Other subnets: unicast configuration profile (Experimental)

Bonjour discovery stays on one network segment. If your phones are on a different VLAN or subnet from the relay,
you have two options:

1. **An mDNS reflector/repeater** on the router (many routers and access points have a "multicast DNS" or
   "Bonjour gateway" setting). This is the cleanest option, and needs no change to the relay.
2. **An Apple configuration profile** that tells iPhone, iPad or Mac where the printer is without Bonjour.
   This is Experimental: it hasn't been validated with this relay.

For either option, **add the client subnet to `ALLOWED_NETWORKS`**. The relay accepts print jobs only from its own
subnets by default:

```dotenv
ALLOWED_NETWORKS=198.51.100.0/24
```

A minimal profile uses Apple's AirPrint payload (`com.apple.airprint`). `IPAddress` may be an IP or a host name,
`ResourcePath` is `printers/<QUEUE_NAME>`, and `Port` needs iOS 11 or later
([Apple: AirPrint payload](https://developer.apple.com/documentation/devicemanagement/airprint)). Generate the two
`PayloadUUID` values with `uuidgen`.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadVersion</key><integer>1</integer>
  <key>PayloadIdentifier</key><string>local.airprint-relay</string>
  <key>PayloadUUID</key><string>REPLACE-WITH-UUIDGEN-1</string>
  <key>PayloadDisplayName</key><string>Legacy Printer (AirPrint relay)</string>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadType</key><string>com.apple.airprint</string>
      <key>PayloadVersion</key><integer>1</integer>
      <key>PayloadIdentifier</key><string>local.airprint-relay.printer</string>
      <key>PayloadUUID</key><string>REPLACE-WITH-UUIDGEN-2</string>
      <key>PayloadDisplayName</key><string>AirPrint</string>
      <key>AirPrint</key>
      <array>
        <dict>
          <key>IPAddress</key><string>192.0.2.20</string>
          <key>ResourcePath</key><string>printers/legacy-printer</string>
          <key>Port</key><integer>631</integer>
        </dict>
      </array>
    </dict>
  </array>
</dict>
</plist>
```

Save it as `airprint-relay.mobileconfig`, AirDrop or e-mail it to the device, then install it under
**Settings › General › VPN & Device Management**. The relay has to keep the address you put in the profile, so give
it a DHCP reservation.
