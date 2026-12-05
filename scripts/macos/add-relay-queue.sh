#!/bin/bash
# Add the relay as a printer on a Mac by address (useful when Bonjour discovery is blocked,
# e.g. across VLANs). Normally you don't need this: System Settings > Printers & Scanners > "+"
# lists the relay automatically.
#
#   scripts/macos/add-relay-queue.sh RELAY_HOST [QUEUE_NAME] [LOCAL_NAME]
#   e.g. scripts/macos/add-relay-queue.sh nas.local legacy-printer
# SPDX-License-Identifier: MIT
set -euo pipefail

host=${1:?usage: add-relay-queue.sh RELAY_HOST [QUEUE_NAME] [LOCAL_NAME]}
queue=${2:-legacy-printer}
local_name=${3:-${queue}-relay}
port=${CUPS_PORT:-631}
uri="ipp://$host:$port/printers/$queue"

command -v lpadmin >/dev/null || { echo "lpadmin not found (this script is for macOS)" >&2; exit 1; }
echo "Checking $uri ..."
if ! ipptool -q -T 10 "$uri" get-printer-attributes.test; then
  echo "The relay did not answer at $uri. Check the host name, port and QUEUE_NAME." >&2
  exit 1
fi
# "everywhere" = driverless IPP: the Mac reads paper sizes, duplex and colour from the relay.
lpadmin -p "$local_name" -E -v "$uri" -m everywhere -D "$queue via AirPrint relay" -L "$host"
echo "Added printer '$local_name'. Print a test page with any PDF, for example:"
echo "  lp -d $local_name ~/Desktop/some.pdf"
echo "or, from a clone of the repository: lp -d $local_name tests/fixtures/plain.txt"
