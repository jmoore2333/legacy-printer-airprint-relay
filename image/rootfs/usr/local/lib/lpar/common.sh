# shellcheck shell=sh
# Shared helpers for legacy-printer-airprint-relay (sourced, POSIX sh).
# SPDX-License-Identifier: MIT

# shellcheck disable=SC2034 # used by the scripts that source this file
LPAR_SHARE=/usr/local/share/lpar
LPAR_STATE_DIR=/etc/cups/lpar
LPAR_RUNTIME_ENV=/run/lpar/env
LPAR_MDNS_STATE=/run/lpar/mdns # "established <name>", "conflict-loop" or "failed <reason>"
CUPSD_SOCKET=/run/cups/cups.sock
LPAR_ADMIN_GECOS="legacy-printer-airprint-relay admin" # marks the account the relay created

log() { printf '[lpar] %s\n' "$*" >&2; }
warn() { printf '[lpar] WARNING: %s\n' "$*" >&2; }
die() {
  printf '[lpar] ERROR: %s\n' "$*" >&2
  exit 1
}

# Filter: in text that may quote a device URI, replace a user name and password with "***". It
# hides everything from "//" to the last "@" before the next "/", which is too much rather than
# too little if the text is not what was expected.
mask_uri_credentials() { sed 's#//[^/]*@#//***@#g'; }

# Normalise a boolean-ish value to "true"/"false"; dies on anything else.
bool() {
  case "$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')" in
    1 | true | yes | on) echo true ;;
    0 | false | no | off | '') echo false ;;
    *) die "$1 must be true or false (got '$2')" ;;
  esac
}

is_uint() {
  case "$1" in
    '' | *[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

# True if $1 is an IPv4 address written as four decimal numbers (0-255).
is_ipv4() {
  case "$1" in
    '' | *[!0-9.]* | .* | *. | *..*) return 1 ;;
  esac
  ( # subshell: IFS and the positional parameters stay the caller's
    IFS=.
    # shellcheck disable=SC2086 # split on the dots; only digits and dots get here
    set -- $1
    [ $# -eq 4 ] || exit 1
    for octet in "$@"; do
      [ ${#octet} -le 3 ] && [ "$octet" -le 255 ] || exit 1
    done
  )
}

# True if $1 looks like an IPv6 address: hexadecimal groups with at least two colons (an embedded
# IPv4 tail is allowed). cupsd does the full parse; this keeps other text out of its Allow lines.
is_ipv6() {
  case "$1" in
    *[!0-9A-Fa-f:.]* | *:::*) return 1 ;;
    *:*:*) [ ${#1} -le 45 ] ;;
    *) return 1 ;;
  esac
}

# Paper table: PPD keyword -> "width height pwg-name" (points, PWG 5101.1 self-describing name).
paper_info() {
  case "$1" in
    Letter) echo "612 792 na_letter_8.5x11in" ;;
    Legal) echo "612 1008 na_legal_8.5x14in" ;;
    Executive) echo "522 756 na_executive_7.25x10.5in" ;;
    A4) echo "595 842 iso_a4_210x297mm" ;;
    A5) echo "420 595 iso_a5_148x210mm" ;;
    *) return 1 ;;
  esac
}
# shellcheck disable=SC2034 # used by the scripts that source this file
SUPPORTED_PAPER="Letter Legal Executive A4 A5"

# Load a printer profile (KEY=VALUE lines). Values only fill variables that are unset or empty,
# so anything passed explicitly in the container environment wins. (Compose files commonly pass
# unset settings through as empty strings, so empty counts as "not set".)
load_profile() {
  name=$1
  case "$name" in
    *[!A-Za-z0-9._-]* | '') die "PRINTER_PROFILE '$name' is not a valid profile name" ;;
  esac
  file="$LPAR_SHARE/profiles/$name.env"
  [ -f "$file" ] || die "unknown PRINTER_PROFILE '$name' (available: $(list_profiles))"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in '' | '#'*) continue ;; esac
    key=${line%%=*}
    value=${line#*=}
    case "$key" in
      *[!A-Z0-9_]* | '' | [0-9]*) die "bad line in profile $name: $line" ;;
    esac
    # A profile describes a printer model and nothing else (profiles/README.md). Any other key is
    # refused: a misspelt one would be ignored without a word, and a profile must not be able to
    # change the installation it is used in (addresses, access rules, passwords).
    case "$key" in
      MODEL_NAME | MANUFACTURER | LANGUAGE_LEVEL | RESOLUTION | COLOR | DUPLEX | PAGE_MARGIN) ;;
      *) die "profile $name: '$key' is not a profile key (allowed: MODEL_NAME, MANUFACTURER, LANGUAGE_LEVEL, RESOLUTION, COLOR, DUPLEX, PAGE_MARGIN)" ;;
    esac
    eval "already=\${$key:+set}"
    # shellcheck disable=SC2154 # assigned by the eval above
    if [ "$already" != set ]; then
      export "$key=$value"
    fi
  done <"$file"
  log "loaded printer profile '$name'"
}

list_profiles() {
  for f in "$LPAR_SHARE"/profiles/*.env; do
    [ -f "$f" ] || continue
    b=${f##*/}
    printf '%s ' "${b%.env}"
  done
}

# Escape text for inclusion in XML element content.
xml_escape() {
  printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'
}

# True if something on this host/namespace already listens on TCP port $1 (IPv4 or IPv6).
# Returns 2 if the kernel's socket tables cannot be read (caller decides how to treat "unknown").
port_in_use() {
  hex=$(printf '%04X' "$1")
  # /proc/net/tcp6 is missing on kernels booted without IPv6; only pass the tables that exist.
  set --
  for f in /proc/net/tcp /proc/net/tcp6; do [ -r "$f" ] && set -- "$@" "$f"; done
  [ $# -gt 0 ] || return 2
  rc=0
  awk -v p=":$hex" 'NR > 1 && FNR > 1 && $4 == "0A" && substr($2, length($2) - 4) == p { found = 1 } END { exit !found }' \
    "$@" 2>/dev/null || rc=$?
  [ "$rc" -le 1 ] || return 2
  return "$rc"
}

# Name of the interface holding the IPv4 default route (empty if there is none).
default_route_if() {
  awk '$2 == "00000000" && $8 == "00000000" { print $1; exit }' /proc/net/route 2>/dev/null || true
}

# True if interface $1 is point-to-point (VPN tunnels such as wg0 or tun0).
is_point_to_point() {
  flags=$(cat "/sys/class/net/$1/flags" 2>/dev/null) || return 1
  [ $((flags & 0x10)) -ne 0 ]
}

# Wait until our own cupsd (process $1) answers on its local socket; at most $2 seconds.
# Only the relay's socket is used: without it, CUPS clients would fall back to localhost:631,
# which with host networking may be another print server on the host.
wait_for_cupsd() {
  i=0
  while [ "$i" -lt "${2:-30}" ]; do
    kill -0 "$1" 2>/dev/null || return 1
    if [ -S "$CUPSD_SOCKET" ] && lpstat -h "$CUPSD_SOCKET" -r 2>/dev/null | grep -qx 'scheduler is running'; then
      return 0
    fi
    i=$((i + 1))
    sleep 1
  done
  return 1
}
