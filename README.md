# procwatch

A tiny, dependency-free watchdog for long-running processes. No daemon, no
dependencies beyond bash and coreutils — just a script you run from cron.

## The problem

A long-running process can fail in two ways:

1. **It dies.** The PID is gone, nothing runs.
2. **It freezes.** The process is still alive, but it stopped producing output.

Checking the PID alone only catches the first case. procwatch checks both:
the process is alive **and** its output is fresh. If either check fails, it
runs your restart command.

## How it works

Each run (typically from cron every 1–2 minutes):

1. Reads the PID file and checks the process is alive (`kill -0`).
2. Finds the newest file in `WATCH_DIR` (or checks `WATCH_FILE`) and verifies
   it was modified within `MAX_AGE_SEC`.
3. If both checks pass, it exits quietly.
4. If either fails, it runs `RESTART_CMD` and logs the result.

A lockfile prevents overlapping runs. A lock whose owner process is gone is
treated as stale and removed.

## Requirements

- Linux with bash and GNU coreutils (`find`, `stat`, `date`, `sort`).
- The watched process must write a PID file and produce output files
  (logs, segments, snapshots — anything with a modification time).

## Install

```sh
sudo ./install.sh
```

This installs `procwatch.sh` to `/usr/local/sbin/` and the example config to
`/etc/procwatch/`.

## Configure

Copy the example and edit it:

```sh
sudo cp /etc/procwatch/procwatch.conf.example /etc/procwatch/myservice.conf
sudo nano /etc/procwatch/myservice.conf
```

| Setting       | Required | Description |
| ------------- | -------- | ----------- |
| `PIDFILE`     | yes      | PID file written by the watched process. |
| `WATCH_DIR`   | one of the two | Directory whose newest file proves output is fresh. |
| `WATCH_FILE`  | one of the two | Single file to watch (wins over `WATCH_DIR`). |
| `MAX_AGE_SEC` | no (default 90) | Output is stale if the newest file is older than this, in seconds. |
| `RESTART_CMD` | yes      | Command run when the process is dead or its output is stale. Must restart the process. |
| `LOG_FILE`    | no       | Where to append log lines (empty = no log file). |
| `LOCK_FILE`   | no (default `$PIDFILE.lock`) | Lockfile path. |

## Run from cron

```cron
*/2 * * * * root /usr/local/sbin/procwatch.sh --config /etc/procwatch/myservice.conf
```

## Example

A backup job that writes a snapshot file every minute:

```sh
PIDFILE="/var/run/backup.pid"
WATCH_DIR="/var/backups/hourly"
MAX_AGE_SEC=300
RESTART_CMD="/usr/local/sbin/backup-start.sh"
LOG_FILE="/var/log/procwatch-backup.log"
```

If the backup process dies, or no snapshot appears for 5 minutes, the
restart command runs.

## Usage

```sh
procwatch.sh --config FILE [--check-only] [--verbose]
procwatch.sh --help | --version
```

- `--check-only`: only check, never run the restart command.
- `--verbose`: also print log lines to stdout.

Exit codes: `0` = healthy (or check-only run), `1` = usage/config error,
`2` = restart command failed.

## Test

```sh
bash test/test.sh
```

The self-test starts a dummy producer, verifies procwatch leaves it alone
while healthy, then kills it and verifies procwatch restarts it — covering
the dead-process case, the stale-output case, `--check-only`, and the
lockfile.

## License

MIT. See [LICENSE](LICENSE).
