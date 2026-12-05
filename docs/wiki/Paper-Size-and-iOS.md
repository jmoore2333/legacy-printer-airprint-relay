# Paper Size and iOS

**Symptom:** you have a Letter printer, but the iPhone print sheet offers A4, A5 and A6, or defaults to a size
that isn't loaded. The job then stalls, prints scaled, or comes out on the wrong paper.

The relay fixes this by default. This page explains the cause, what `PAPER_SIZE` and `EXTRA_PAPER_SIZES` change,
and how to check what your iPhone is told.

## Root cause: `ReadyPaperSizes`

iOS doesn't build its paper list from the PPD or from the Bonjour TXT record. It asks the print server over IPP
(`Get-Printer-Attributes`) and uses **`media-col-ready` / `media-ready`**, the paper the printer says is loaded.

In CUPS 2.4, cupsd computes those two attributes as the **intersection** of:

- the paper sizes in the queue's PPD, and
- cupsd's **`ReadyPaperSizes`** list (a `cupsd.conf` directive).

When `ReadyPaperSizes` isn't set, cupsd picks a default list based on its default paper size: `Letter, Legal,
Tabloid, 4x6, Env10` if the default is Letter, and `A4, A3, A5, A6, EnvDL` if it's A4 (CUPS source,
`scheduler/conf.c`). Debian and Ubuntu build CUPS with libpaper, and in a container with no locale libpaper
reports **A4**. So a stock Debian- or Ubuntu-based CUPS container tells every iPhone that A4, A5 and A6 are loaded,
whatever the printer actually holds. The CUPS maintainer confirms that iOS uses `media-col-ready` and that
`ReadyPaperSizes` controls it in [OpenPrinting/cups#738](https://github.com/OpenPrinting/cups/issues/738).

Some common "fixes" do nothing for AirPrint:

- `lpoptions -o media=Letter` only writes a per-user client default file inside the container. It never reaches
  IPP clients.
- Editing the default page size in the CUPS web UI changes the PPD default, not `media-ready`.
- Hand-editing a PPD down to Letter only "works" by accident: the intersection becomes empty, and iOS falls back
  to other attributes.

## What the relay does

From `PAPER_SIZE` (default `Letter`) and the optional `EXTRA_PAPER_SIZES`, the relay sets everything consistently
on every start:

| Setting | Value |
| --- | --- |
| cupsd `DefaultPaperSize` | `PAPER_SIZE` |
| cupsd `ReadyPaperSizes` | `PAPER_SIZE` followed by `EXTRA_PAPER_SIZES` |
| `/etc/papersize` (libpaper) | `PAPER_SIZE` in lower case |
| Template PPD | Contains **only** `PAPER_SIZE` + `EXTRA_PAPER_SIZES`, with `PAPER_SIZE` as the default |
| Vendor PPD (`PPD_FILE`) or `PPD_MODEL` | The PPD keeps all its sizes. The relay checks that `PAPER_SIZE` is one of them and sets it as the queue default. |

The result for clients is that `media-default` is your `PAPER_SIZE`, and `media-ready` / `media-col-ready` contain
exactly the ready sizes. The start-up self-check confirms `media-default` and `media-ready` and stops the container
if they're wrong.

Supported names, which are case-sensitive PPD names: `Letter`, `Legal`, `Executive`, `A4`, `A5`.

| You set | iPhone offers (template driver) | Status |
| --- | --- | --- |
| `PAPER_SIZE=Letter` (default) | US Letter only | **Tested** (e2e `capabilities`; maintainer's iPhone) |
| `PAPER_SIZE=A4` | A4 only | **Tested** by e2e `a4_simplex` (IPP attributes and the A4 PostScript sent to the printer); not yet tried on an iPhone |
| `PAPER_SIZE=Letter`, `EXTRA_PAPER_SIZES=Legal` | Letter and Legal | Expected |

> [!CAUTION]
> Keep `EXTRA_PAPER_SIZES` empty unless you really load several sizes. In
> [OpenPrinting/cups#738](https://github.com/OpenPrinting/cups/issues/738), the CUPS maintainer notes that several
> ready sizes on one input source can confuse iOS into picking an unexpected default. The fix is in CUPS 2.5, and
> this image ships CUPS 2.4.

## Check what clients are told

### From a Mac (no install needed)

`ipptool` ships with macOS:

```sh
ipptool -tv ipp://192.0.2.20:631/printers/legacy-printer get-printer-attributes.test \
  | grep -E 'media-(default|ready|col-ready|supported) '
```

### From the relay itself

```sh
docker compose exec airprint-relay sh -c \
  'ipptool -tv ipp://localhost:631/printers/legacy-printer get-printer-attributes.test' \
  | grep -E 'media-(default|ready|col-ready|supported) '
```

Use your own `QUEUE_NAME`, and your `CUPS_PORT` if you changed it. For a Letter-only setup the output should be:

```text
media-default (keyword) = na_letter_8.5x11in
media-supported (keyword) = na_letter_8.5x11in
media-ready (keyword) = na_letter_8.5x11in
media-col-ready (collection) = {media-size={x-dimension=21590 y-dimension=27940} media-bottom-margin=423 ...}
```

For A4 the names are `iso_a4_210x297mm` and `x-dimension=21000 y-dimension=29700`. Sizes are in hundredths of a
millimetre.

`docker compose exec airprint-relay lpar-status` shows `media-supported` together with the other advertised
attributes.

## Caching on iPhone and Mac

Clients read the attributes when they open the print sheet or add the printer, but they may hold on to old values
for a while. After you change `PAPER_SIZE`, duplex or colour, re-create the container and then:

- **iPhone/iPad:** close the print sheet completely and open it again. If the old options persist, turn Wi-Fi off
  and on, or wait a few minutes. These are practical tips, not guarantees.
- **Mac:** macOS stores a driver for the printer when you add it. Remove the printer in System Settings ›
  Printers & Scanners and add it again.
- **Name changes:** if you also changed `AIRPRINT_NAME`, the old name can stay in the list until its Bonjour record
  expires.

## Related

- [Configuration-Reference](Configuration-Reference#printer-model-and-driver) for the paper variables
- [Troubleshooting](Troubleshooting#iphone-shows-the-wrong-paper-sizes)
- [How-It-Works](How-It-Works) for the full request flow
