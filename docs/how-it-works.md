[← Back to the README](../README.md)

# How it works

1. Reads the token from `~/.cgm-librelinkup-swiftbar/cache/token` and calls `/llu/connections`.
2. Signs in again (`/llu/auth/login`, password from the Keychain, new token cached; follows a region redirect and
   stops with a hint when new terms must be accepted) **only** when there is no
   token or the server rejected it (HTTP 401/403). Network errors, 5xx or 429 do not trigger a sign-in: the last
   known reading is shown instead. After a rejected sign-in the plugin waits `LOGIN_BACKOFF_MIN` minutes
   (state in `~/.cgm-librelinkup-swiftbar/cache/loginfail`) before trying again.
3. Takes the latest reading from the first connection (`data[0]`) and computes its age from the UTC
   `FactoryTimestamp` field.
4. Saves each valid reading to `~/.cgm-librelinkup-swiftbar/cache/last`; if the API cannot be reached, shows it marked `⚠️offline`.
5. Appends the reading to the CSV log and shows an alert if the value is out of range or data has stopped arriving.
6. Loads texts from `i18n/<lang>.lang` (English fallback).
7. Prints SwiftBar output: first line is the menu bar item, everything after `---` is the dropdown.

## Performance

Requests use `--connect-timeout 5` (and a 15 s total limit), so a hung network does not freeze the menu for long.

The script runs every minute, so it avoids spawning processes: one `curl`, two `jq` calls (one to extract the
reading, one to split its fields) and two `date` calls. Everything else uses bash built-ins. The timestamp is parsed
in bash, the language is detected once and cached in `~/.cgm-librelinkup-swiftbar/cache/lang` (re-detected when the macOS global
preferences change), the account hash is computed at sign-in and stored with the token, and CSV de-duplication uses a
marker file instead of reading the log. A run takes roughly a third of the time of earlier versions.

Files in `~/.cgm-librelinkup-swiftbar/cache/` (all private, safe to delete; they are rebuilt):

| File | Holds |
|---|---|
| `token` | session token, user id and account hash |
| `last` | the last reading (shown while offline) |
| `delta` | current and previous reading, for the *Change* line |
| `sensor` | sensor activation time, warm-up minutes and a flag that its start is in `events.csv` |
| `gmi`, `gmi.lock` | cached GMI result, recomputed hourly by a background job (the lock marks a running job) |
| `lang` | detected macOS language |
| `logged` | epoch of the last logged reading (de-duplication, gap filling) |
| `region`, `client_version` | learned region redirect and client version |
| `lasterror` | the last failed exchange with the server (time, URL, HTTP status, curl status, the reply), shown by clicking an error line |
| `report.check`, `report.week`, `report.month` | when `REPORT_AUTO` last checked, and the week and the month it last saved a report for |
| `stuck` | the value, the first and the latest reading of the current run of one and the same value, and the number of readings in it (for the value not changing alert) |
| `sensor.check`, `sensor.report` | when the automatic sensor change report last looked (hourly), and the sensor start it was made for |
| `training` | the end (an epoch) of the training mode (the low alert is at `TRAINING_LOW` until then) |
| `highsince` | the start and the latest reading of the current stretch above `GLUCOSE_HIGH` (for the long high alert) |
| `loginfail` | time, kind and code of the last rejected sign-in (back-off) |
| `alert.{low,high,nodata}` | time of the last alert of each kind (a short-lived `.lock` guards the update); `alert.sensor` holds the activation time of the sensor already announced |
| `patient` | id of the person shown and the `LLU_PATIENT` it was chosen with (caches are dropped when it changes) |
| `snooze` | end time (epoch) of the alert snooze |
| `recent` | the last ~30 minutes of fresh readings (`epoch value`), for the predictive low alert |
| `recent.cleared` | how many lines `notes.csv` had when *Notes → Recent → Clear recent notes* was used (the recent notes start afresh after it) |
| `targets` | target range reported by the Libre app (used as threshold defaults) |
| `logged.<epoch>` | claim on the reading being logged, so parallel runs write one row |
| `menubar.b64` | the menu bar picture of the image style: its key and the base64 PNG, always this one file |

`events.csv` (sensor starts) and `notes.csv` (your notes) live in the log folder next to the daily `*.log` files.

The `report/` (with `archive/` for the saved weekly and monthly reports) and `export/` folders next to `cache/` hold the generated HTML reports and CSV exports (not caches; you can delete them).

## Security notes

- The API response is untrusted: the reading time shown in the menu is formatted by the plugin from the parsed UTC
  timestamp, never copied from the response (a `|` in it could inject SwiftBar parameters such as `shell=`).
- The password lives in the Keychain and is handed to `jq` via an environment variable and to `curl` via stdin,
  so it is not visible in `ps`. The session token is not passed in `curl` arguments either: the `Authorization`
  header is given through curl's config input (`-K`, a file descriptor), so it does not show up in `ps` for the
  fraction of a second a request takes. Tokens with unexpected characters are never used or stored.
- The session token in `~/.cgm-librelinkup-swiftbar/cache/token` is `600`. Anyone who can read it can fetch your data until it expires.
- Your e-mail address is kept in `~/.cgm-librelinkup-swiftbar/config`, not in the script, so it is not committed with the code.
