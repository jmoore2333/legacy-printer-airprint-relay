# Printer Off and Job Retention

**Short version:** if you print while the printer is switched off, the job waits on the relay and prints when the
printer comes back. With the defaults nothing is cancelled after 3 hours, and waiting jobs survive container
restarts and re-creation.

This page explains the three CUPS mechanisms involved, how to tune them, and how to see or cancel waiting jobs.

## The three layers

```mermaid
flowchart TD
    J[Job accepted by the relay] --> B{Socket backend connects to printer}
    B -- connected --> OK[Job sent, completed]
    B -- refused or unreachable --> R[Retry after 5 s, 10 s ... then every 30 s]
    R --> B
    R -- contimeout reached, default 7 days --> F[Backend reports failure]
    B -- printer drops mid-job --> F
    F --> H[retry-job: hold JOB_RETRY_INTERVAL, default 300 s]
    H -- fewer than JOB_RETRY_LIMIT tries --> B
    H -- JOB_RETRY_LIMIT reached, default 5 --> X[Job aborted]
    J -. MAX_JOB_TIME set and job not finished in time .-> C[Job cancelled]
```

### 1. The socket backend waits for the printer

For `socket://` printers (JetDirect / port 9100), CUPS's `socket` backend keeps trying to connect while the
printer is unreachable or refuses the connection. It waits 5 s after the first failure, adding 5 s per attempt up
to 30 s between attempts. It gives up only after **`contimeout`**, which defaults to **604800 s (7 days)**
(CUPS source `backend/socket.c`). While it waits, the job is `processing`, and the printer state message is one of:

- `The printer may not exist or is unavailable at this time.` (host down: the printer is off)
- `The printer is unreachable at this time.` (no route)
- `The printer is in use.` (connection refused, for example while the printer is warming up or busy with another
  computer's job)

### 2. `MaxJobTime` would cancel the job, so the relay turns it off

cupsd also has a "stuck job" timer, `MaxJobTime`. Its CUPS default is **10800 s (3 hours)**: a job that still
hasn't printed 3 hours after cupsd started sending it is cancelled with `Canceling stuck job after 10800 seconds.`
A printer left off overnight would lose its jobs that way.

The relay sets **`MAX_JOB_TIME=0`** (never cancel) by default.

### 3. `retry-job` handles failures

The queue's error policy is `retry-job`. When the backend reports a failure, because the printer went off
**in the middle of a job** or because `contimeout` ran out, cupsd holds the job (`Job held for 300 seconds since
it could not be sent.`) and tries again. It does this up to `JOB_RETRY_LIMIT` times (default 5), waiting
`JOB_RETRY_INTERVAL` seconds (default 300) between tries, and then aborts the job (`Job aborted after 5
unsuccessful attempts.`). Each new try starts the backend again with a fresh `contimeout`.

> [!NOTE]
> The 3-hour cancellation is caused by `MaxJobTime`, not by the error policy. Older setups credited
> `printer-error-policy=retry-job` for "printer off" resilience, but that policy only matters once the backend
> gives up, or when a job fails part-way through.

A job that was partly sent when the printer died is sent again **from the beginning** on the next try, so some
pages may print twice.

## Tuning

| Goal | Setting |
| --- | --- |
| Give up on jobs after a day | `MAX_JOB_TIME=86400` |
| Abort jobs for an unreachable printer after about 6½ hours instead of waiting (see the warning below) | `PRINTER_URI=socket://192.0.2.10:9100/?contimeout=3600` |
| Retry mid-job failures more often | `JOB_RETRY_INTERVAL=60`, `JOB_RETRY_LIMIT=10` |
| CUPS stock behaviour (cancel after 3 h) | `MAX_JOB_TIME=10800` |

> [!WARNING]
> Lowering `contimeout` shortens how long jobs wait; it doesn't just stop the backend retrying. Once it runs out,
> `retry-job` holds the job for `JOB_RETRY_INTERVAL` (300 s), starts the backend again with a fresh `contimeout`,
> and aborts the job after `JOB_RETRY_LIMIT` (5) failed attempts. The job is then discarded after about
> (`JOB_RETRY_LIMIT` + 1) × `contimeout` plus `JOB_RETRY_LIMIT` × `JOB_RETRY_INTERVAL`: for a 60-second `contimeout`,
> about half an hour; for `contimeout=3600`, about 6½ hours. For a printer that is switched off overnight, leave
> `contimeout` at its 7-day default.

`socket://` URI options need a `/` before the `?`, as in `socket://192.0.2.10:9100/?snmp=false`. Without it, cupsd rejects the
URI, so the relay refuses to start with `PRINTER_URI options need a '/' before '?', e.g. …`.

`MAX_JOB_TIME`, `JOB_RETRY_LIMIT` and `JOB_RETRY_INTERVAL` take whole seconds/counts and are written to
`cupsd.conf` on every start. See [Configuration-Reference](Configuration-Reference#printer-off-behaviour).

**Limits.** Because waiting jobs never expire by default, the relay caps what can pile up in the spool volume
(which usually sits on the NAS's data volume): at most **200 MB per job** (`MaxRequestSize`) and **100 waiting
jobs** (`MaxJobsPerPrinter`). A larger job, or a job sent while 100 are already waiting, is refused with an error
on the client. These limits are fixed; for ordinary documents and photos they are far away.

## What survives what

| Event | Waiting jobs | Queue configuration |
| --- | --- | --- |
| Printer switched off, then on | Printed when it's back | Unchanged |
| Container restart (`docker restart`, or the restart policy after a crash) | Kept | Kept |
| Container killed without warning (out-of-memory kill, `docker kill`; a power cut of the host is Expected to end the same way) | **Kept**, including a job accepted seconds before (job state is written to disk at once, `DirtyCleanInterval 0`) | Kept |
| Container re-created (environment change, image update, Portainer "Update the stack") | **Kept** (the `/var/spool/cups` volume) | Re-applied from the environment |
| Host or NAS reboot | Expected to be kept (volume, plus `restart: unless-stopped`); part of the release gate | Kept |
| `docker compose down -v`, or deleting the volumes | **Lost** | Rebuilt on the next start |

Jobs that have already completed keep their history (`PreserveJobHistory Yes`), but their document files are
deleted (`PreserveJobFiles No`).

## Seeing waiting jobs

The examples use the Compose service name `airprint-relay`. With plain Docker or Portainer, use
`docker exec <container-name> …` instead (`docker ps` shows the name).

```sh
# Summary: queue state, jobs not completed, advertised attributes, mDNS records
docker compose exec airprint-relay lpar-status

# Jobs with their status line, for example "The printer may not exist or is unavailable at this time."
docker compose exec airprint-relay lpstat -l -o

# Recent completed, cancelled or aborted jobs
docker compose exec airprint-relay lpstat -W completed -o
```

In a browser, the CUPS web UI (on by default) is readable from your LAN: `http://192.0.2.20:631/jobs` and
`http://192.0.2.20:631/printers/legacy-printer`.

With `LOG_LEVEL=info`, the container log (`docker logs`) shows each job's progress, for example
`Job held for 300 seconds since it could not be sent.`

## Cancelling jobs

```sh
# One job (the id is shown by lpstat, e.g. legacy-printer-12)
docker compose exec airprint-relay cancel legacy-printer-12

# Every job in the queue
docker compose exec airprint-relay cancel -a legacy-printer
```

From the LAN, a client may cancel only **its own** jobs, matched by the user name it states when it prints. That
name isn't verified (stock CUPS behaviour), so a client that knows another user's name can cancel that user's
jobs. Cancelling every job at once needs either the commands above or the admin login, if you enabled one.

## What's tested

| Behaviour | Status | Evidence |
| --- | --- | --- |
| Jobs sent while a socket printer is off wait and then print (PDF, PostScript, text) | **Tested** | e2e `printer_off_then_on`: 3 jobs held 30 s, then delivered as PostScript with the Letter page setup |
| With the default `MAX_JOB_TIME=0`, a waiting job is not cancelled | **Tested** | e2e `default_holds` (90 s) |
| `MAX_JOB_TIME` cancels a stuck job, which proves the knob CUPS defaults to 3 h | **Tested** | e2e `max_job_time` (60 s) |
| A waiting job survives container re-creation and then prints | **Tested** | e2e `recreate_during_outage` |
| A job accepted 2 s before the container is killed (SIGKILL) is still waiting afterwards and then prints | **Tested** | e2e `kill_during_outage` |
| A waiting job survives a power cut or reboot of the host | Expected | The job is on disk as soon as it is accepted; the reboot check is part of the maintainer's [release gate](Maintainers-Release-Gate) |
| A job waiting longer than 3 hours on real hardware | **Tested** | Synology DSM 7.4 (x86_64): two jobs sent while the printer was unreachable were retried every 30 s for 3 h 30 m and completed seconds after it came back, past the point where stock CUPS cancels them |
| A real printer powered off overnight | Expected | Part of the maintainer's [release gate](Maintainers-Release-Gate) |
| Printer powered off mid-job is retried (`retry-job`) | Expected | Follows from CUPS behaviour; part of the release gate |
| A short `contimeout` runs out, `retry-job` holds and retries the job, and it is aborted after `JOB_RETRY_LIMIT` attempts | **Tested** | e2e `contimeout_chain` (`contimeout=5`, `JOB_RETRY_LIMIT=2`, `JOB_RETRY_INTERVAL=5`): the job ends up aborted. A probe with the same values logged `Job held …` twice, then `Job aborted after 2 unsuccessful attempts.` about 46 s after submission |
| `lpd://` and `ipp://` printers while off | Expected | Those backends have their own retry logic, which isn't tested here |

## Related

- [Troubleshooting](Troubleshooting#jobs-are-stuck-or-never-print)
- [How-It-Works](How-It-Works)
