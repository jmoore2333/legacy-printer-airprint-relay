#!/usr/bin/env bash
# End-to-end tests for legacy-printer-airprint-relay.
#
#   tests/e2e/run.sh            # run everything (~6 minutes)
#   tests/e2e/run.sh boot mdns  # run selected tests (the relay is started as needed)
#   KEEP=1 tests/e2e/run.sh     # leave the test stack running afterwards for inspection
#
# Needs only Docker + Compose v2. LPAR_IMAGE selects the image under test, E2E_PROFILE the printer
# profile, E2E_DUPLEX=false a simplex printer, and E2E_PROJECT / E2E_SUBNET_PREFIX (e.g. 172.30.98)
# let several runs share one Docker host. E2E_HEALTH_TIMEOUT (seconds, default 90) gives a slow
# (e.g. emulated) relay longer to become healthy.
# SPDX-License-Identifier: MIT
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here"
export LPAR_IMAGE=${LPAR_IMAGE:-legacy-printer-airprint-relay:dev}
E2E_ADMIN_PASSWORD="e2e-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"
export E2E_ADMIN_PASSWORD
PROJECT=${E2E_PROJECT:-lpar-e2e}
NET=${E2E_SUBNET_PREFIX:-172.30.99} # first three octets of the private test network
export E2E_SUBNET_PREFIX=$NET
export E2E_PRINTER_URI=${E2E_PRINTER_URI:-socket://$NET.10:9100}
RELAY=$NET.5
QURI="ipp://$RELAY:631/printers/e2e"
LETTER=na_letter_8.5x11in
A4=iso_a4_210x297mm
SOCAT_IMAGE=alpine/socat@sha256:82ad20f6f6e29b91ff33b6662d24063522b1378f08fd8569cd3ab412cac13f50

passed=0 failed=0 failures=()
dc() { docker compose -f compose.test.yaml -p "$PROJECT" "$@"; }
client() { dc exec -T client "$@"; }
note() { printf '    # %s\n' "$*"; }
ok() { passed=$((passed + 1)); printf 'ok - %s\n' "$1"; }
not_ok() {
  failed=$((failed + 1))
  failures+=("$1")
  printf 'not ok - %s\n' "$1"
  [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/    # /'
  return 0
}

cleanup() {
  if [ "${KEEP:-0}" = 1 ]; then
    echo "# KEEP=1: stack '$PROJECT' left running"
  else
    dc --profile sink --profile outside down -v --remove-orphans >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

wait_healthy() {
  local id status
  for _ in $(seq 1 "${E2E_HEALTH_TIMEOUT:-90}"); do
    id=$(dc ps -q relay 2>/dev/null || true)
    if [ -n "$id" ]; then
      status=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}|{{.State.Status}}' "$id" 2>/dev/null || true)
      case "$status" in
        healthy\|*) return 0 ;;
        *\|exited | *\|dead) break ;;
      esac
    fi
    sleep 1
  done
  echo "relay did not become healthy (last: ${status:-none})" >&2
  dc logs --no-color relay 2>&1 | tail -40 >&2
  return 1
}

# (Re)create the relay with the current E2E_* environment and wait for it.
relay_up() {
  dc up -d --force-recreate relay >/dev/null 2>&1
  dc up -d client >/dev/null 2>&1
  wait_healthy
}
sink_on() { dc --profile sink up -d sink >/dev/null 2>&1; }
sink_off() { dc --profile sink stop sink >/dev/null 2>&1 || true; }
sink_reset() {
  sink_off
  # The capture volume is mounted by the sink and by the client. Both containers have to be gone
  # before Docker will remove it; with the client still there, the removal failed unnoticed and
  # the next test read the previous test's output.
  dc --profile sink rm -f sink >/dev/null 2>&1 || true
  dc rm -sf client >/dev/null 2>&1 || true
  docker volume rm "${PROJECT}_sink-out" >/dev/null 2>&1 || true
  dc up -d client >/dev/null 2>&1 # mounts a new, empty capture volume
  if [ -n "$(received)" ]; then
    echo "sink_reset: the capture still holds output from an earlier test" >&2
    return 1
  fi
}
received() { client sh -c 'cat /sink/received.prn 2>/dev/null' || true; }

submit() { # submit FILE [lp options...] -> prints job id
  local out
  out=$(client lp -h "$RELAY:631" -d e2e "$@" 2>&1) || {
    echo "lp failed: $out" >&2
    return 1
  }
  printf '%s\n' "$out" | sed -n 's/^request id is e2e-\([0-9]*\).*/\1/p'
}
job_attr() { # job_attr ID ATTR
  client ipptool -T 10 -tv -d "job_id=$1" "$QURI" /ipp/get-job.test 2>/dev/null |
    sed -n "s/^ *$2 ([^)]*) = //p" | head -n 1
}
wait_job_state() { # wait_job_state ID STATE TIMEOUT
  local s
  for _ in $(seq 1 "$3"); do
    s=$(job_attr "$1" job-state)
    [ "$s" = "$2" ] && return 0
    sleep 1
  done
  echo "job $1 is '$s', expected '$2' after $3s ($(job_attr "$1" job-state-message))" >&2
  return 1
}
is_waiting() { # job is held because the printer is unreachable
  case "$(job_attr "$1" job-state)" in pending | processing) return 0 ;; *) return 1 ;; esac
}

sides() { # duplex|simplex according to E2E_DUPLEX
  case "${E2E_DUPLEX:-true}" in true) echo duplex ;; *) echo simplex ;; esac
}

capabilities() { # capabilities MEDIA duplex|simplex [INFO]
  local args=(-d "media=$1" -d "$2=1")
  [ -n "${3:-}" ] && args+=(-d "info=$3")
  client ipptool -T 15 -t "${args[@]}" "$QURI" /ipp/capabilities.test 2>&1
}

# ------------------------------------------------------------------------------------------------
t_config_validation() {
  local out dir name="config: invalid settings fail fast with a clear message"
  dir=$(mktemp -d)
  printf 'MODEL_NAME=Acme Laser 9000\nDUPLX=true\n' >"$dir/typo.env"
  printf 'MODEL_NAME=Acme Laser 9000\nALLOWED_INTERFACES=all\n' >"$dir/reach.env"
  chmod 755 "$dir" && chmod 644 "$dir"/*.env
  local -a cases=(
    "PRINTER_URI is required|"
    "is not supported|-e PRINTER_URI=socket://192.0.2.10:9100 -e PAPER_SIZE=letter"
    "well-known default|-e PRINTER_URI=socket://192.0.2.10:9100 -e CUPS_ADMIN_PASSWORD=change-me"
    "need a '/' before '?'|-e PRINTER_URI=socket://192.0.2.10:9100?contimeout=5"
    "unknown PRINTER_PROFILE|-e PRINTER_URI=socket://192.0.2.10:9100 -e PRINTER_PROFILE=nope"
    "without '.local'|-e PRINTER_URI=socket://192.0.2.10:9100 -e AVAHI_HOSTNAME=nas-airprint.local"
    "AVAHI_HOSTNAME must be a host name|-e PRINTER_URI=socket://192.0.2.10:9100 -e AVAHI_HOSTNAME=nas_airprint"
    "is not a comma-separated interface list|-e PRINTER_URI=socket://192.0.2.10:9100 -e AVAHI_DENY_INTERFACES=eth0;x"
    "at most 63 bytes|-e PRINTER_URI=socket://192.0.2.10:9100 -e AIRPRINT_NAME=$(printf 'x%.0s' {1..64})"
    "invalid prefix length|-e PRINTER_URI=socket://192.0.2.10:9100 -e ALLOWED_NETWORKS=192.0.2.0/99"
    "would allow every address|-e PRINTER_URI=socket://192.0.2.10:9100 -e ALLOWED_NETWORKS=0.0.0.0/0"
    "MODEL_NAME may only contain|-e PRINTER_URI=socket://192.0.2.10:9100 -e MODEL_NAME=Laser(Pro)"
    "existing system account|-e PRINTER_URI=socket://192.0.2.10:9100 -e CUPS_ADMIN_PASSWORD=e2e-long-password -e CUPS_ADMIN_USER=lp"
    "SELFCHECK must be 'strict' or 'warn'|-e PRINTER_URI=socket://192.0.2.10:9100 -e SELFCHECK=strcit"
    "must not contain line breaks|-e PRINTER_URI=socket://192.0.2.10:9100 -e CUPS_ADMIN_PASSWORD=abcdefgh"$'\r'"ijkl"
    "CUPS_ADMIN_PASSWORD_FILE is not a readable file|-e PRINTER_URI=socket://192.0.2.10:9100 -e CUPS_ADMIN_PASSWORD_FILE=/etc"
    "is not a readable file inside the container|-e PRINTER_URI=socket://192.0.2.10:9100 -e PPD_FILE=/etc"
    "uses a dotted netmask|-e PRINTER_URI=socket://192.0.2.10:9100 -e ALLOWED_NETWORKS=0.0.0.0/0.0.0.0"
    "is not an address or CIDR|-e PRINTER_URI=socket://192.0.2.10:9100 -e ALLOWED_NETWORKS=192.0.2.300/24"
    "is not an address or CIDR|-e PRINTER_URI=socket://192.0.2.10:9100 -e ALLOWED_NETWORKS=10"
    "is not allowed (DNS-rebinding risk)|-e PRINTER_URI=socket://192.0.2.10:9100 -e CUPS_SERVER_ALIAS=*"
    "RESOLUTION must be at least 1|-e PRINTER_URI=socket://192.0.2.10:9100 -e RESOLUTION=0"
    "leaves no printable area|-e PRINTER_URI=socket://192.0.2.10:9100 -e PAGE_MARGIN=400"
    "PRINTER_URI is not a URI (expected|-e PRINTER_URI=user:s3cr3t@192.0.2.10"
    # A raw '@' or '/' inside a password: cupsd would read the wrong host, and lpadmin's complaint
    # would quote the rest of the password. (No test value may be echoed: see the s3cr3t check below.)
    "more than one '@' before the host|-e PRINTER_URI=socket://user:pa@s3cr3t@192.0.2.10:9100"
    "has an '@' after the host part|-e PRINTER_URI=socket://user:pa/s3cr3t@192.0.2.10:9100"
    # A profile may set model keys only: a misspelt key, or one that would change the installation.
    "'DUPLX' is not a profile key|-e PRINTER_URI=socket://192.0.2.10:9100 -e PRINTER_PROFILE=typo -v $dir/typo.env:/usr/local/share/lpar/profiles/typo.env:ro"
    "'ALLOWED_INTERFACES' is not a profile key|-e PRINTER_URI=socket://192.0.2.10:9100 -e PRINTER_PROFILE=reach -v $dir/reach.env:/usr/local/share/lpar/profiles/reach.env:ro"
    # A driver model that ships in the image and offers Letter, Legal and A4, but not A5.
    "EXTRA_PAPER_SIZES entry 'A5' is not offered|-e PRINTER_URI=socket://192.0.2.10:9100 -e PPD_MODEL=drv:///sample.drv/epson9.ppd -e EXTRA_PAPER_SIZES=A5"
    # 'warn' is accepted: this run gets past the SELFCHECK check and stops at the one after it.
    "set only one of PPD_FILE or PPD_MODEL|-e PRINTER_URI=socket://192.0.2.10:9100 -e SELFCHECK=warn -e PPD_FILE=/ppd/x.ppd -e PPD_MODEL=x"
  )
  local c expect envs
  for c in "${cases[@]}"; do
    expect=${c%%|*} envs=${c#*|}
    # shellcheck disable=SC2086 # envs is a list of -e flags
    if out=$(docker run --rm --network none $envs "$LPAR_IMAGE" 2>&1); then
      not_ok "$name" "container started although it should have failed ($envs)"
      rm -rf "$dir"
      return
    fi
    if ! grep -qF "$expect" <<<"$out"; then
      not_ok "$name" "expected '$expect' for ($envs), got: $out"
      rm -rf "$dir"
      return
    fi
    if grep -qF 's3cr3t' <<<"$out"; then
      not_ok "$name" "the output shows part of a password from PRINTER_URI (case: $expect)"
      rm -rf "$dir"
      return
    fi
  done
  rm -rf "$dir"
  ok "$name"
}

t_config_accepted() {
  local name="config: valid but less common settings start (IPv6 network, LPD option, URI and file passwords)"
  local dir c id logs problem=""
  dir=$(mktemp -d)
  printf 'e2e-crlf-password\r\n' >"$dir/pw"
  chmod 644 "$dir/pw"
  # Each line: text the log or cupsd.conf must contain | docker run flags.
  local -a runs=(
    "Allow [2001:db8::]/32|-e PRINTER_URI=socket://192.0.2.10:9100 -e ALLOWED_NETWORKS=2001:db8::/32,2001:db8::7,192.0.2.0/24"
    "lpd://192.0.2.10/queue?format=l|-e PRINTER_URI=lpd://192.0.2.10/queue?format=l"
    "-> ipp://***@192.0.2.10/ipp/print|-e PRINTER_URI=ipp://user:s3cr3t@192.0.2.10/ipp/print"
    "remote administration enabled|-e PRINTER_URI=socket://192.0.2.10:9100 -e CUPS_ADMIN_PASSWORD_FILE=/run/secrets/pw -v $dir/pw:/run/secrets/pw:ro"
  )
  for c in "${runs[@]}"; do
    # shellcheck disable=SC2086 # the second field is a list of flags
    id=$(docker run -d --network none ${c#*|} "$LPAR_IMAGE")
    for _ in $(seq 1 60); do
      logs=$(docker logs "$id" 2>&1)
      grep -qF '[lpar] ready' <<<"$logs" && break
      [ "$(docker inspect -f '{{.State.Status}}' "$id" 2>/dev/null)" = running ] || break
      sleep 1
    done
    logs="$logs
$(docker exec "$id" cat /etc/cups/cupsd.conf 2>/dev/null || true)
$(docker exec "$id" lpar-status 2>&1 || true)"
    docker rm -f -v "$id" >/dev/null 2>&1 || true # -v: the image declares volumes; do not leave them behind
    if ! grep -qF '[lpar] ready' <<<"$logs"; then
      problem="did not start (${c#*|}): $(grep -m 3 -E 'ERROR|Bad |Unknown ' <<<"$logs" | tr '\n' ' ')"
    elif ! grep -qF -- "${c%%|*}" <<<"$logs"; then
      problem="started, but '${c%%|*}' is missing (${c#*|})"
    elif grep -qF 's3cr3t' <<<"$logs"; then
      problem="the log or lpar-status shows the password from PRINTER_URI"
    fi
    [ -z "$problem" ] || break
  done
  rm -rf "$dir"
  if [ -z "$problem" ]; then ok "$name"; else not_ok "$name" "$problem"; fi
}

t_port_conflict() {
  local out name="config: a busy port 631 (e.g. the NAS's own CUPS) stops the relay with a clear error"
  local blocker="${PROJECT}-port-blocker"
  docker rm -f "$blocker" >/dev/null 2>&1 || true
  docker run -d --name "$blocker" --network none "$SOCAT_IMAGE" TCP-LISTEN:631,fork,reuseaddr SYSTEM:true >/dev/null
  sleep 1
  if out=$(docker run --rm --network "container:$blocker" -e PRINTER_URI=socket://192.0.2.10:9100 "$LPAR_IMAGE" 2>&1); then
    not_ok "$name" "relay started although port 631 was taken"
  elif grep -q 'already in use' <<<"$out"; then
    ok "$name"
  else
    not_ok "$name" "$out"
  fi
  docker rm -f "$blocker" >/dev/null 2>&1 || true
}

t_licenses() {
  local out name="image: every Debian package keeps its copyright file; the relay's licence and notices are included"
  # shellcheck disable=SC2016 # expanded by the shell inside the container
  out=$(docker run --rm --network none --entrypoint sh "$LPAR_IMAGE" -c '
    for p in $(dpkg-query -W -f "\${db:Status-Status} \${Package}\n" | awk "\$1 == \"installed\" { print \$2 }"); do
      [ -e "/usr/share/doc/${p%%:*}/copyright" ] || echo "no copyright file: $p"
    done
    for f in LICENSE THIRD_PARTY_NOTICES.md; do
      [ -s "/usr/share/doc/legacy-printer-airprint-relay/$f" ] || echo "missing $f"
    done' 2>&1)
  if [ -z "$out" ]; then ok "$name"; else not_ok "$name" "$out"; fi
}

t_boot() {
  local name="boot: relay becomes healthy and logs contain no secrets"
  dc --profile sink --profile outside down -v --remove-orphans >/dev/null 2>&1 || true
  export E2E_PAPER_SIZE=Letter E2E_DUPLEX=${E2E_DUPLEX:-true} E2E_MAX_JOB_TIME=0 E2E_PRINTER_INFO="E2E Relay"
  if ! relay_up; then
    not_ok "$name" "relay not healthy"
    return
  fi
  local logs
  logs=$(dc logs --no-color relay 2>&1)
  if grep -qF "$E2E_ADMIN_PASSWORD" <<<"$logs"; then
    not_ok "$name" "admin password found in container logs"
  elif grep -qE '^[^|]*\| \+ ' <<<"$logs"; then
    not_ok "$name" "shell xtrace output found in logs"
  elif ! grep -q 'self-check passed' <<<"$logs"; then
    not_ok "$name" "self-check line missing"
  else
    ok "$name"
  fi
}

t_capabilities() {
  local out name
  name="ipp: LAN client sees Letter-only media, monochrome, $(sides), PDF + URF"
  if out=$(capabilities "$LETTER" "$(sides)" "E2E Relay"); then ok "$name"; else not_ok "$name" "$out"; fi
}

t_admin_denied() {
  local out name="security: unauthenticated LAN client cannot add printers"
  if out=$(client ipptool -T 10 -t "$QURI" /ipp/admin-denied.test 2>&1); then
    not_ok "$name" "CUPS-Add-Modify-Printer succeeded without credentials"
  elif grep -qiE 'unauthorized|forbidden|not-authorized|not-possible' <<<"$out"; then
    ok "$name"
  else
    not_ok "$name" "$out"
  fi
}

t_admin_tls() {
  local out name="security: admin pages and admin IPP operations refuse plain HTTP (credentials never sent in clear text)"
  out=$(dc --profile sink run --rm --no-deps --entrypoint wget sink -S -O /dev/null "http://$RELAY:631/admin/" 2>&1 || true)
  if ! grep -qE '426|Upgrade Required' <<<"$out"; then
    not_ok "$name" "/admin/ over HTTP: $out"
    return
  fi
  # An unauthenticated Pause-Printer over plain HTTP must be answered with 426 (upgrade to TLS),
  # not with a 401 Basic-auth challenge that a client would answer with the password in clear text.
  # The IPP request is written by hand (busybox wget cannot post binary data) and sent with socat.
  local len body_len
  len=$(printf '\\%03o' "${#QURI}")
  body_len=$((88 + ${#QURI}))
  out=$(dc --profile sink run --rm --no-deps --entrypoint sh sink -c "
    {
      printf 'POST /printers/e2e HTTP/1.1\\r\\nHost: $RELAY:631\\r\\nContent-Type: application/ipp\\r\\nContent-Length: $body_len\\r\\nConnection: close\\r\\n\\r\\n'
      printf '\002\000\000\020\000\000\000\001\001\107\000\022attributes-charset\000\005utf-8\110\000\033attributes-natural-language\000\002en\105\000\013printer-uri\000$len$QURI\003'
      sleep 3
    } | socat - TCP:$RELAY:631 | head -n 1" 2>&1 || true)
  if grep -qE '426|Upgrade Required' <<<"$out"; then ok "$name"; else not_ok "$name" "Pause-Printer over HTTP: $out"; fi
}

t_other_network() {
  local id ip out name="security: a container on another Docker network of the host cannot print (ALLOWED_INTERFACES=auto)"
  id=$(dc ps -q relay)
  ip=$(docker inspect -f "{{with index .NetworkSettings.Networks \"${PROJECT}_outside\"}}{{.IPAddress}}{{end}}" "$id" 2>/dev/null || true)
  if [ -z "$ip" ]; then
    not_ok "$name" "relay has no address on the second network"
    return
  fi
  out=$(dc --profile outside run --rm --no-deps --entrypoint wget outsider -S -O /dev/null "http://$ip:631/printers/e2e" 2>&1 || true)
  if grep -q '403 Forbidden' <<<"$out"; then ok "$name"; else not_ok "$name" "expected 403 Forbidden: $out"; fi
}

t_healthcheck() {
  local id name="health: healthcheck fails while the queue rejects jobs or is stopped"
  id=$(dc ps -q relay)
  rx() { docker exec "$id" "$@" >/dev/null 2>&1; }
  if ! rx lpar-healthcheck; then
    not_ok "$name" "healthcheck fails on a healthy relay"
    return
  fi
  rx cupsreject e2e
  if rx lpar-healthcheck; then
    rx cupsaccept e2e
    not_ok "$name" "healthy while the queue rejects jobs"
    return
  fi
  rx cupsaccept e2e
  rx cupsdisable e2e
  if rx lpar-healthcheck; then
    rx cupsenable e2e
    not_ok "$name" "healthy while the queue is stopped"
    return
  fi
  rx cupsenable e2e
  if rx lpar-healthcheck; then ok "$name"; else not_ok "$name" "not healthy again after re-enabling the queue"; fi
}

t_mdns() {
  local out name="mdns: AirPrint service visible on the network with correct TXT keys"
  out=$(client sh -c '
    mkdir -p /run/dbus; [ -f /run/dbus/pid ] || dbus-daemon --system --fork
    avahi-daemon -c 2>/dev/null || avahi-daemon --no-chroot -D
    sleep 3
    timeout 10 avahi-browse -rtp _universal._sub._ipp._tcp 2>/dev/null' || true)
  out=$(grep '^=' <<<"$out" | grep "$RELAY" || true)
  if [ -z "$out" ]; then
    not_ok "$name" "no _universal._sub._ipp._tcp record from the relay"
    return
  fi
  local k
  local duplex_txt='"Duplex=T"'
  [ "$(sides)" = duplex ] || duplex_txt='"Duplex=F"'
  for k in '"rp=printers/e2e"' '"Color=F"' "$duplex_txt" '"URF=V1.4' '"pdl=application/pdf' '"PaperMax=<legal-A4"'; do
    if ! grep -qF "$k" <<<"$out"; then
      not_ok "$name" "TXT key $k missing: $out"
      return
    fi
  done
  if grep -q '"air=' <<<"$out"; then
    not_ok "$name" "TXT must not contain air= (breaks iOS paper/finishing pickers)"
    return
  fi
  ok "$name"
}

t_ppd_lint() {
  local out name="ppd: rendered template passes cupstestppd in all variants"
  # shellcheck disable=SC2016 # expanded by the shell inside the container
  out=$(client sh -c '
    set -e
    for paper in Letter A4 Legal; do for duplex in true false; do for ll in 2 3; do for color in false true; do
      f=/tmp/t-$paper-$duplex-$ll-$color.ppd
      PAPER_SIZE=$paper PAPER_SIZES="$paper Executive" DUPLEX=$duplex LANGUAGE_LEVEL=$ll COLOR=$color \
        MODEL_NAME="Test Model 9000" MANUFACTURER=Test lpar-render-ppd "$f"
      cupstestppd -W all "$f" >/tmp/lint.out 2>&1 || { echo "== $f"; cat /tmp/lint.out; exit 1; }
    done; done; done; done
    echo all-pass' 2>&1) || true
  if grep -q all-pass <<<"$out"; then ok "$name"; else not_ok "$name" "$out"; fi
}

t_printer_off_then_on() {
  local name="outage: jobs wait while the printer is off and print when it comes back"
  sink_reset
  client sh -c 'ps2pdf /fixtures/vector.ps /tmp/test.pdf' # the PDF is generated, not committed
  local j1 j2 j3
  if ! j1=$(submit /fixtures/vector.ps) || ! j2=$(submit /tmp/test.pdf) || ! j3=$(submit /fixtures/plain.txt); then
    not_ok "$name" "submit failed"
    return
  fi
  note "jobs $j1 $j2 $j3 submitted with the printer off; waiting 30s"
  sleep 30
  local j
  for j in $j1 $j2 $j3; do
    is_waiting "$j" || {
      not_ok "$name" "job $j not waiting: $(job_attr "$j" job-state) / $(job_attr "$j" job-state-message)"
      return
    }
  done
  note "printer-off message: $(job_attr "$j1" job-printer-state-message)"
  sink_on
  for j in $j1 $j2 $j3; do
    wait_job_state "$j" completed 120 || {
      not_ok "$name" "job $j did not complete after the printer came back"
      return
    }
  done
  local data
  data=$(received)
  if [ "$(grep -c '%!PS-Adobe' <<<"$data")" -lt 3 ]; then
    not_ok "$name" "expected 3 PostScript jobs at the printer, got $(grep -c '%!PS-Adobe' <<<"$data")"
  elif ! grep -q '/PageSize\[612 792\]' <<<"$data"; then
    not_ok "$name" "Letter PageSize setup code not found in delivered PostScript"
  else
    ok "$name"
  fi
}

t_default_holds() {
  local name="retention: with default MAX_JOB_TIME=0 a held job is not cancelled (90s check)"
  sink_off
  local j
  j=$(submit /fixtures/plain.txt) || {
    not_ok "$name" "submit failed"
    return
  }
  sleep 90
  if is_waiting "$j"; then
    ok "$name"
    client cancel -h "$RELAY:631" "e2e-$j" >/dev/null 2>&1 || true
  else
    not_ok "$name" "job $j is $(job_attr "$j" job-state): $(job_attr "$j" job-state-message)"
  fi
}

t_recreate_during_outage() {
  local name="outage: a held job survives container recreation (spool volume) and then prints"
  sink_reset
  local j
  j=$(submit /fixtures/vector.ps) || {
    not_ok "$name" "submit failed"
    return
  }
  sleep 5
  relay_up || {
    not_ok "$name" "relay not healthy after recreate"
    return
  }
  is_waiting "$j" || {
    not_ok "$name" "job $j lost after recreate: $(job_attr "$j" job-state)"
    return
  }
  sink_on
  if wait_job_state "$j" completed 120 && grep -q '%!PS-Adobe' <<<"$(received)"; then
    ok "$name"
  else
    not_ok "$name" "job $j did not print after recreate"
  fi
}

t_kill_during_outage() {
  local j name="outage: a job sent seconds before the relay is killed is not lost"
  sink_reset
  j=$(submit /fixtures/plain.txt) || {
    not_ok "$name" "submit failed"
    return
  }
  sleep 2
  dc kill relay >/dev/null 2>&1 # SIGKILL: no chance to save state on the way out
  dc start relay >/dev/null 2>&1
  wait_healthy || {
    not_ok "$name" "relay not healthy after the kill"
    return
  }
  is_waiting "$j" || {
    not_ok "$name" "job $j lost after the kill: $(job_attr "$j" job-state)"
    return
  }
  sink_on
  if wait_job_state "$j" completed 120; then ok "$name"; else not_ok "$name" "job $j did not print after the restart"; fi
}

t_idempotent() {
  local name="idempotency: restart keeps the driver; env changes apply on recreate"
  dc restart relay >/dev/null 2>&1
  wait_healthy || {
    not_ok "$name" "not healthy after restart"
    return
  }
  # Only look at log lines written after the last shutdown.
  if ! dc logs --no-color relay 2>&1 | awk '/\[lpar\] stopping/ { buf = "" } { buf = buf $0 "\n" } END { printf "%s", buf }' |
    grep -q 'driver unchanged'; then
    not_ok "$name" "driver was re-uploaded on a plain restart"
    return
  fi
  E2E_PRINTER_INFO="E2E Relay Renamed" relay_up || {
    not_ok "$name" "not healthy after env change"
    return
  }
  local out queues
  out=$(capabilities "$LETTER" "$(sides)" "E2E Relay Renamed") || {
    not_ok "$name" "printer-info change not applied: $out"
    return
  }
  queues=$(client lpstat -h "$RELAY:631" -e 2>/dev/null | wc -l | tr -d ' ')
  if [ "$queues" = 1 ]; then ok "$name"; else not_ok "$name" "expected 1 queue, found $queues"; fi
}

t_max_job_time() {
  local name="retention: MAX_JOB_TIME=60 cancels a stuck job (proves the knob CUPS defaults to 3h)"
  sink_off
  E2E_MAX_JOB_TIME=60 relay_up || {
    not_ok "$name" "relay not healthy"
    return
  }
  local j
  j=$(submit /fixtures/plain.txt) || {
    not_ok "$name" "submit failed"
    return
  }
  if wait_job_state "$j" canceled 150; then
    note "cancel reason: $(job_attr "$j" job-state-reasons)"
    ok "$name"
  else
    not_ok "$name" "job $j was not cancelled by MaxJobTime"
  fi
}

t_docker_run_hardened() {
  local name="docker run: the documented hardened flags (repeated --cap-add) start a healthy relay"
  local c="${PROJECT}-docker-run" status=""
  docker rm -fv "$c" >/dev/null 2>&1 || true
  # Same flags as examples/docker-run.md (one --cap-add per capability; a comma list is rejected).
  if ! docker run -d --name "$c" --cap-drop ALL --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER \
    --cap-add SETUID --cap-add SETGID --cap-add KILL --cap-add NET_BIND_SERVICE \
    --security-opt no-new-privileges:true -e PRINTER_URI=socket://192.0.2.10:9100 "$LPAR_IMAGE" >/dev/null 2>&1; then
    not_ok "$name" "docker run rejected the documented flags"
    return
  fi
  for _ in $(seq 1 120); do
    status=$(docker inspect -f '{{.State.Health.Status}}|{{.State.Status}}' "$c" 2>/dev/null || true)
    case "$status" in healthy\|* | *\|exited) break ;; esac
    sleep 1
  done
  if [ "${status%%|*}" = healthy ]; then
    ok "$name"
  else
    not_ok "$name" "status '$status': $(docker logs "$c" 2>&1 | tail -n 15)"
  fi
  docker rm -fv "$c" >/dev/null 2>&1 || true
}

t_contimeout_chain() {
  local name="retention: a short contimeout gives up and retry-job aborts after JOB_RETRY_LIMIT tries (why the URI example must not lower it)"
  sink_off
  E2E_PRINTER_URI="socket://$NET.10:9100/?contimeout=5" E2E_JOB_RETRY_LIMIT=2 E2E_JOB_RETRY_INTERVAL=5 relay_up || {
    not_ok "$name" "relay not healthy"
    return
  }
  local j
  j=$(submit /fixtures/plain.txt) || {
    not_ok "$name" "submit failed"
    return
  }
  if wait_job_state "$j" aborted 150; then
    note "abort message: $(job_attr "$j" job-state-message)"
    ok "$name"
  else
    not_ok "$name" "job $j was not aborted after the retry budget"
  fi
}

t_a4_simplex() {
  local name="paper: PAPER_SIZE=A4 + DUPLEX=false is advertised and printed as A4 one-sided"
  sink_reset
  sink_on
  E2E_PAPER_SIZE=A4 E2E_DUPLEX=false E2E_MAX_JOB_TIME=0 relay_up || {
    not_ok "$name" "relay not healthy"
    return
  }
  local out j
  out=$(capabilities "$A4" simplex) || {
    not_ok "$name" "$out"
    return
  }
  j=$(submit /fixtures/plain.txt) || {
    not_ok "$name" "submit failed"
    return
  }
  if wait_job_state "$j" completed 120 && grep -q '/PageSize\[595 842\]' <<<"$(received)"; then
    ok "$name"
  else
    not_ok "$name" "A4 job not delivered with A4 page setup"
  fi
}

ALL=(config_validation config_accepted port_conflict licenses docker_run_hardened boot capabilities healthcheck admin_denied admin_tls other_network mdns ppd_lint
  printer_off_then_on default_holds recreate_during_outage kill_during_outage idempotent max_job_time contimeout_chain
  a4_simplex)
selected=("$@")
[ ${#selected[@]} -gt 0 ] || selected=("${ALL[@]}")

echo "# image: $LPAR_IMAGE"
started=false
for t in "${selected[@]}"; do
  case "$t" in
    config_validation | config_accepted | port_conflict | licenses | docker_run_hardened) ;; # no test stack needed
    *)
      [ "$t" = boot ] || [ "$started" = true ] || t_boot
      started=true
      ;;
  esac
  "t_$t"
done

echo "# passed: $passed  failed: $failed"
if [ "$failed" -gt 0 ]; then
  printf '# failed: %s\n' "${failures[@]}"
  echo "# --- relay logs (tail) ---"
  dc logs --no-color relay 2>&1 | tail -60 | sed 's/^/# /'
  exit 1
fi
