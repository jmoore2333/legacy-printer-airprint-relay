#!/usr/bin/env bash
# Fail if the repository contains personal or LAN details: private IPv4 addresses (including
# CGNAT/Tailscale 100.64.0.0/10), IPv6 ULA/link-local addresses, MAC addresses, home-directory paths
# (macOS, Linux, Windows), stray e-mail addresses, vendor PPD files (most may not be redistributed),
# and anything listed in an untracked .privacy-denylist file (one fixed string per line; keep
# personal strings there, never in this script). Binary files are scanned through `strings`.
#
#   scripts/privacy-check.sh               # scan the working tree (tracked + untracked, not ignored)
#   scripts/privacy-check.sh --history     # also scan every commit on every ref: diffs, messages,
#                                          # author/committer identities and time-zone offsets
#                                          # (the maintainer's gate before anything is pushed)
#   scripts/privacy-check.sh --range A..B  # also scan the commits in A..B: diffs and messages,
#                                          # without identities or trailers (what CI runs, so a
#                                          # contributor's or Dependabot's own address never fails it)
# SPDX-License-Identifier: MIT
set -euo pipefail
export LC_ALL=C # binary content and non-UTF-8 bytes must not trip tr/grep
cd "$(git rev-parse --show-toplevel 2>/dev/null || (cd "$(dirname "$0")/.." && pwd))"

mode=tree range=
case "${1:-}" in
  '') ;;
  --history) mode=history ;;
  --range)
    mode=range
    range=${2:?usage: privacy-check.sh --range <rev-range>}
    ;;
  *)
    echo "usage: $0 [--history | --range <rev-range>]" >&2
    exit 2
    ;;
esac

# Private-range IPv4 addresses. Test-only networks used by tests/e2e are allowed explicitly.
private_ip='(^|[^0-9.])((10\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168)\.[0-9]{1,3}\.[0-9]{1,3}|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]{1,3}\.[0-9]{1,3})'
allowed_ip='172\.30\.(98|99)\.[0-9]+|192\.168\.64\.0/24' # e2e nets; apple/container default vmnet
# IPv6 unique-local (fc00::/7) and link-local (fe80::/10) addresses, and MAC addresses.
private_ip6='(^|[^0-9A-Za-z])[fF][cCdDeE][0-9a-fA-F]{2}:[0-9a-fA-F]{0,4}:'
mac='(^|[^0-9A-Fa-f:-])([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}([^0-9A-Fa-f:-]|$)|(^|[^0-9A-Fa-f:-])([0-9A-Fa-f]{2}-){5}[0-9A-Fa-f]{2}([^0-9A-Fa-f:-]|$)'
home_path='/(Users|home)/[a-z][a-z0-9._-]+|[A-Za-z]:\\+Users\\+[A-Za-z]' # matched case-insensitively
allowed_home='/home/(runner|user|pi|username)([^a-z0-9._-]|$)'
email='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
allowed_email='(j@moore\.nyc|noreply@|@users\.noreply\.github\.com|@example\.(com|org|net)|git@github\.com|support@github\.com)'

files=()
while IFS= read -r -d '' f; do files+=("$f"); done < <(git ls-files -z --cached --others --exclude-standard)

status=0
report() {
  printf 'privacy-check: %s\n' "$1" >&2
  status=1
}

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

scan() { # scan LABEL < text
  local label=$1 hits
  tr -d '\000' >"$tmp"
  hits=$(grep -naE "$private_ip" "$tmp" | grep -vE "$allowed_ip" || true)
  [ -z "$hits" ] || report "$label: private IP address: $(head -n 3 <<<"$hits")"
  hits=$(grep -naE "$private_ip6" "$tmp" || true)
  [ -z "$hits" ] || report "$label: private IPv6 address: $(head -n 3 <<<"$hits")"
  hits=$(grep -naE "$mac" "$tmp" || true)
  [ -z "$hits" ] || report "$label: MAC address: $(head -n 3 <<<"$hits")"
  hits=$(grep -naiE "$home_path" "$tmp" | grep -viE "$allowed_home" || true)
  [ -z "$hits" ] || report "$label: home-directory path: $(head -n 3 <<<"$hits")"
  hits=$(grep -noaE "$email" "$tmp" | grep -vE "$allowed_email" || true)
  [ -z "$hits" ] || report "$label: e-mail address: $(head -n 3 <<<"$hits")"
  if [ -f .privacy-denylist ]; then
    local word
    while IFS= read -r word || [ -n "$word" ]; do
      [ -n "$word" ] && [ "${word:0:1}" != '#' ] || continue
      if grep -qaiF -- "$word" "$tmp"; then report "$label: contains a denylisted string"; fi
    done <.privacy-denylist
  fi
}

for f in "${files[@]+"${files[@]}"}"; do
  [ -f "$f" ] || continue
  case "$f" in scripts/privacy-check.sh) continue ;; esac
  if file -b --mime "$f" 2>/dev/null | grep -q 'charset=binary'; then
    # Binary files (images): scan their printable strings, which include PNG text chunks and EXIF.
    if command -v strings >/dev/null 2>&1; then scan "$f (binary)" < <(strings -n 6 "$f"); fi
  else
    # shellcheck disable=SC2094 # scan only reads
    scan "$f" <"$f"
  fi
done

# Vendor PPDs are usually licensed for verbatim redistribution only, which MIT does not allow.
ppds=$(git ls-files --cached -- '*.ppd' '*.PPD' '*.ppd.gz' '*.PPD.gz')
[ -z "$ppds" ] || report "vendor PPD file(s) committed (keep them out of the repository): $(head -n 3 <<<"$ppds")"

if [ "$mode" != tree ] && git rev-parse --verify HEAD >/dev/null 2>&1; then
  log=$(mktemp)
  trap 'rm -f "$tmp" "$log"' EXIT
  if [ "$mode" = history ]; then
    # Content of every commit (diffs and messages; trailers naming people are their own choice).
    git log -p --text --all --format='%B' -- . ':(exclude)scripts/privacy-check.sh' >"$log"
    scan "git history" < <(grep -viaE '^(signed-off-by|co-authored-by):' "$log" || true)
    # Identities and time-zone offsets only for commits not on any remote yet, i.e. your own outgoing
    # work. Contributors' published commits are theirs to sign as they like. Commit with TZ=UTC.
    scan "unpushed commit identities" < <(git log --branches --not --remotes --format='%an <%ae>%n%cn <%ce>')
    offsets=$(git log --branches --not --remotes --format='%h %ad %cd' --date=format:%z | awk '$2 != "+0000" || $3 != "+0000"')
    [ -z "$offsets" ] || report "unpushed commits: dates with a time-zone offset other than +0000 (rewrite them before pushing; see CONTRIBUTING): $(head -n 3 <<<"$offsets")"
  else
    git log -p --text --format='%B' "$range" -- . ':(exclude)scripts/privacy-check.sh' >"$log"
    # Trailers name the people involved (Signed-off-by, Co-authored-by); those are their own choice.
    scan "commits $range" < <(grep -viaE '^(signed-off-by|co-authored-by):' "$log" || true)
  fi
fi

if [ "$status" = 0 ]; then echo "privacy-check: clean (${#files[@]} files${range:+, commits $range}$([ "$mode" = history ] && echo ', full history'))"; fi
exit "$status"
