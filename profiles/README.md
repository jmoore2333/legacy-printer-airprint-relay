# Printer profiles

A printer profile is a small text file that describes one printer **model** for the relay's built-in generic
PostScript driver: its name, PostScript level, resolution, and whether it prints in colour and two-sided. Choose one
with `PRINTER_PROFILE=<name>` and the relay fills in those settings for you.

A profile only describes the model. Everything about *your* installation (printer address, the paper in the tray,
queue name, network settings) stays in your own environment: `.env`, or the stack variables in Portainer.

- Overview and how to choose a driver: [Printer-Profiles](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Printer-Profiles)
- Step-by-step guide to a new profile: [Create-a-Printer-Profile](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Create-a-Printer-Profile)
- Doing it with an AI coding agent: [Agent-Guide-Printer-Profile](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Agent-Guide-Printer-Profile)

## Built-in profiles

| Profile | Printer | Settings | Status |
| --- | --- | --- | --- |
| `generic-postscript` | Any PostScript Level 2 (or later) network printer | mono, Level 2, 600 dpi, one-sided | Default in `compose.yaml`. **Expected** to work with most PostScript lasers. |
| `xerox-docuprint-n17` | Xerox DocuPrint N17 / N17b | mono, Level 2, 600 dpi, two-sided | **Tested** on the N17b (with duplex unit), the reference printer; Expected on the N17 without it. It is also the e2e suite's default profile. The duplex unit is optional hardware on this series, so set `DUPLEX=false` if yours has none. |

Status words follow the
[Compatibility-List](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Compatibility-List): **Tested**
means exercised by the automated e2e suite and/or on the maintainer's hardware, **Expected** means it should work by
design but hasn't been validated yet.

### How profiles get into the image

The image build copies every `profiles/*.env` file except `_template.env` (excluded in `.dockerignore`) to
`/usr/local/share/lpar/profiles/`. A new profile is therefore
available once the image has been rebuilt (`make build`) or a release that contains it has been published. To try a
profile with an image that doesn't contain it yet, bind-mount the file into that directory:

```sh
-v "$PWD/profiles/acme-laser-9000.env:/usr/local/share/lpar/profiles/acme-laser-9000.env:ro"
```

`_template.env` is a starting point to copy; it is not built into the image and cannot be selected.

## File format

```ini
# Acme Laser 9000: mono laser, PostScript Level 3, 1200 dpi, port 9100.
# Tested on Debian 12 (amd64) with PRINTER_URI=socket://<printer-ip>:9100.
# The duplex unit is optional on this model; set DUPLEX=false if yours has none.
MODEL_NAME=Acme Laser 9000
MANUFACTURER=Acme
LANGUAGE_LEVEL=3
RESOLUTION=1200
COLOR=false
DUPLEX=true
```

(Acme is a made-up printer used as the example throughout the docs.)

The loader is deliberately simple. Follow these rules, or the container stops at start with an `[lpar] ERROR: …`
message:

- Write one `KEY=VALUE` per line, starting in the first column, with no spaces around `=`.
- Don't use quotes. They become part of the value, and `MODEL_NAME="Acme Laser 9000"` is then rejected.
- Don't put a comment after a value. `COLOR=false # mono` makes the value `false # mono`.
- Comment lines start with `#` in the first column. Blank lines must be completely empty, because a line that
  contains only spaces is an error.
- Use LF line endings (the repository's `.gitattributes` enforces this).
- Name the file `<manufacturer>-<model>.env` in lowercase letters, digits and hyphens, for example
  `acme-laser-9000.env`. The file name without `.env` is the value for `PRINTER_PROFILE`.

### Keys

| Key | Values | What it does |
| --- | --- | --- |
| `MODEL_NAME` | Letters, digits, spaces and `. / + -`, up to 120 characters | Model name in the generated PPD and in the AirPrint advertisement. Clients see it as `<MODEL_NAME> (AirPrint relay)`. |
| `MANUFACTURER` | Same characters as `MODEL_NAME` | Manufacturer in the generated PPD. |
| `LANGUAGE_LEVEL` | `2` or `3` | PostScript language level of the printer. When unsure, use `2`. |
| `RESOLUTION` | Whole number of dpi, for example `600` | Printer resolution in the generated PPD (the same value horizontally and vertically). |
| `COLOR` | `true` or `false` | Colour PostScript printer. With `false`, clients offer black and white only. |
| `DUPLEX` | `true` or `false` | Duplex unit installed. With `true`, clients offer two-sided printing (long and short edge). |
| `PAGE_MARGIN` (optional) | Whole number of points (1/72 inch), default `12` | Unprintable margin used for the printable area. Raise it only if prints lose content at the edges. |

These keys don't belong in a profile:

- `PAPER_SIZE` and `EXTRA_PAPER_SIZES`. Paper is a site choice, not a model property: it depends on what is loaded
  in the tray, and iOS offers exactly those sizes. See
  [Paper-Size-and-iOS](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Paper-Size-and-iOS).
- Anything about the installation, such as `PRINTER_URI`, `QUEUE_NAME`, the printer names, network, mDNS or admin
  settings. A profile that changes someone's network setup would be a surprise.

The loader refuses any key that is not in the table above and names it in the error, so a misspelt key cannot be
ignored silently.

## Precedence

For every setting the relay uses the first of these that has a value:

1. A **non-empty** variable in the container environment (`.env`, the Portainer stack, `docker run -e`).
2. The profile selected with `PRINTER_PROFILE`.
3. The built-in defaults, which are the same as `generic-postscript`.

An empty value counts as not set. `compose.yaml` passes every variable you haven't set as an empty string, so a blank
`DUPLEX=` in `.env` keeps the profile's value, and `DUPLEX=false` overrides it.

### Profiles and vendor drivers

A profile feeds the **built-in template** driver. If you set `PPD_FILE` (your own vendor PPD) or `PPD_MODEL` (a
driver that ships in the image), that PPD decides colour, duplex and resolution, and the profile's `COLOR`, `DUPLEX`,
`LANGUAGE_LEVEL` and `RESOLUTION` aren't used for the driver. `MODEL_NAME` is still used in the AirPrint
advertisement (the `product` TXT record).

## Adding a profile

The short version, run from a clone of the repository:

```sh
# Start from a vendor PPD you can read (the PPD is only read, never copied into the repository) ...
scripts/profile-from-ppd.sh /tmp/ppd-work/acme-laser-9000.ppd acme-laser-9000
# ... or copy the template and fill it in from the printer's configuration page.
cp profiles/_template.env profiles/acme-laser-9000.env

# Check every value against the real printer, then build and test without a printer:
make build
E2E_PROFILE=acme-laser-9000 tests/e2e/run.sh boot capabilities ppd_lint printer_off_then_on
```

The full process, including testing on the real printer, is in
[Create-a-Printer-Profile](https://github.com/jmoore2333/legacy-printer-airprint-relay/wiki/Create-a-Printer-Profile).

## Contribution checklist

- [ ] The file is `profiles/<manufacturer>-<model>.env`, in lowercase letters, digits and hyphens.
- [ ] The header comment gives the model, mono or colour, PostScript level, resolution and port. It also says how the
      profile was tested (or "Not yet tested on hardware") and mentions optional hardware such as a duplex unit.
- [ ] Only model keys are set: `MODEL_NAME`, `MANUFACTURER`, `LANGUAGE_LEVEL`, `RESOLUTION`, `COLOR`, `DUPLEX`, and
      optionally `PAGE_MARGIN`. The profile has no `PAPER_SIZE`, no addresses and no host names.
- [ ] `COLOR`, `DUPLEX` and `LANGUAGE_LEVEL` were checked against the printer itself (configuration page), not just
      taken from a PPD.
- [ ] `make build` and `E2E_PROFILE=<name> tests/e2e/run.sh boot capabilities ppd_lint printer_off_then_on` pass,
      and the output is in the pull request.
- [ ] The real-printer checklist in Create-a-Printer-Profile is done, or the pull request says the profile hasn't
      been tested on hardware. In that case its row in the Compatibility-List says **Expected**.
- [ ] A row has been added to `docs/wiki/Compatibility-List.md`.
- [ ] `scripts/privacy-check.sh` prints `clean`.
- [ ] `git status` shows only your profile (and the Compatibility-List row), with no `.ppd` or `.ppd.gz` file.

## Never commit vendor PPDs

Most vendor PPD files may not be freely redistributed. For example, OpenPrinting lists Xerox's PostScript PPDs
(including the DocuPrint N17's) as non-free, with the licence
["Only verbatim redistribution"](https://github.com/OpenPrinting/foomatic-db-nonfree/blob/master/db/source/driver/Postscript-Xerox.xml).
This repository is MIT-licensed and doesn't need them:

- The built-in template, an MIT-licensed generic PostScript PPD rendered from the profile at every start, covers
  plain PostScript printers.
- `scripts/profile-from-ppd.sh` only *reads* a PPD to suggest values. It never copies it.
- If you really need a vendor PPD, mount it at run time with `PPD_FILE` from a folder outside the repository.

Keep PPD files outside your clone, for example in `/tmp/ppd-work/`. The `.gitignore` entry for `ppd/*.ppd` is only
a safety net: it doesn't cover compressed `.ppd.gz` files or other folders.
