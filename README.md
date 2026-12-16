# cgm-librelinkup-swiftbar

Tiny SwiftBar plugin, showing your glucose level in the menu.

```
112 →                                  <- menu bar: value (mg/dL or mmol/L) and trend arrow
─────────────────────────────────────
Measured: 15-12-2026 13:07:05 (3 min ago)
```

> **Disclaimer:** this project uses the unofficial LibreLinkUp API and is not affiliated with Abbott.
> It is **not a medical device** and must not replace the official FreeStyle Libre app or reader
> for treatment decisions. The API may change without notice.

## Features

- Current glucose value in mg/dL or mmol/L with a trend arrow (`↓ ↘ → ↗ ↑`), and the change since the previous reading.
- A **Last 24 h** submenu with an hourly text chart (`▂▅▃▄▆`) and statistics from the log: min, max, average, time in range.
- A **GMI (estimated A1C)** submenu for the last 14, 30 and 90 days, computed from the log (see *GMI* below).
- Colour: **red** below `GLUCOSE_LOW` (70 mg/dL), **orange** above `GLUCOSE_HIGH` (180 mg/dL).
- Stale-data warning: if the last reading is older than 10 minutes, its age is shown in the menu bar
  (e.g. `⚠️12m`) and the dropdown says the data may be outdated.
- Password stored in the macOS **Keychain**, never in a file, and never passed in process arguments (`ps`).
- Session token cached in `~/.cgm-librelinkup-swiftbar/cache/token` (mode `600`) and renewed automatically.
- Refreshes every minute.

- Offline mode: when there is no connection the last known reading is shown with `⚠️offline` (and its age).
- Alerts (system dialog + sound): low glucose, optional high glucose, and no data for N minutes (see *Alerts* below).
- CSV log of every reading in `dd-mm-yyyy.log` (`date,time,value_mg_dl`, see *Logging* below).
- Multilingual dropdown: English and Polish included, language auto-detected from macOS (see *Language* below).

## Requirements

| Component | Purpose | Install |
|---|---|---|
| macOS | `security` (Keychain), `shasum`, BSD `date` | |
| [SwiftBar](https://github.com/swiftbar/SwiftBar) | runs the plugin | `brew install --cask swiftbar` |
| `jq` | JSON parsing | `brew install jq` |
| `curl` | HTTP requests | built into macOS |
| LibreLinkUp account | data source | see below |

### LibreLinkUp account

The plugin signs in as a **follower** in LibreLinkUp, not as the sensor owner:

1. In the FreeStyle Libre app (the account of the person wearing the sensor) open the sharing settings
   (*Connected Apps → LibreLinkUp*) and invite the follower's e-mail address.
2. Install the **LibreLinkUp** app on a phone, create an account with that e-mail and accept the invitation.
3. Make sure the LibreLinkUp app shows live readings. The plugin only works once it does.

You will use this account's credentials in the configuration steps below.

## Installation

1. Install the dependencies:
   ```bash
   brew install --cask swiftbar
   brew install jq
   ```
2. Start SwiftBar and choose a plugin folder (e.g. `~/SwiftBar`) on first launch.
   You can change it later in SwiftBar's settings (*Plugin Folder*).
3. Get the script and make it executable:
   ```bash
   git clone git@github.com:gdanecki/cgm-librelinkup-swiftbar.git
   cp cgm-librelinkup-swiftbar/cgm-librelinkup-swiftbar.1m.sh ~/SwiftBar/
   # translations go OUTSIDE the plugin folder (SwiftBar treats every file there as a plugin)
   mkdir -m 700 -p ~/.cgm-librelinkup-swiftbar && cp -r cgm-librelinkup-swiftbar/i18n ~/.cgm-librelinkup-swiftbar/
   chmod +x ~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh
   ```
   The `.1m.` part of the file name sets the refresh interval to 1 minute (`.30s.`, `.5m.` also work).
   There is little point polling more often than once a minute.
4. Create the config file (below) with at least your e-mail, store the password in the Keychain, then choose
   *Refresh All* in SwiftBar:
   ```bash
   cp cgm-librelinkup-swiftbar/config.example ~/.cgm-librelinkup-swiftbar/config
   open -e ~/.cgm-librelinkup-swiftbar/config     # set LLU_EMAIL
   ```

## Configuration

### Working directory

Everything the plugin reads or creates lives in one folder, **`~/.cgm-librelinkup-swiftbar/`** (override with
`CGM_HOME=/other/path`), outside the SwiftBar plugin folder, which would treat every file as a plugin:

```
~/.cgm-librelinkup-swiftbar/
├── config      settings (KEY=value)
├── cache/      token, last reading, language, alert/login state
├── log/        daily CSV logs, dd-mm-yyyy.log
└── i18n/       translations, <code>.lang
```

The folder and everything the plugin writes into it is private (mode `700` / `600`).

Settings live in **`~/.cgm-librelinkup-swiftbar/config`**, outside the script and the repository, so nothing personal is
committed with the code. See [config.example](config.example) for a ready template.

- Format: one `KEY=value` per line, `#` starts a comment line (no inline comments), quotes around values are optional.
- The file is parsed, not executed, and only the keys listed below are read.
- Environment variables of the same name override the file (handy in a terminal:
  `LLU_EMAIL=you@example.com ./cgm-librelinkup-swiftbar.1m.sh`). `LLU_CONFIG=/path/file` selects another config file.
- Without the file, defaults apply and the menu shows a hint to set `LLU_EMAIL`.

| Setting (variable) | Default | Meaning |
|---|---|---|
| `LLU_EMAIL` | *(empty)* | LibreLinkUp account e-mail. **Required**: until set, the menu shows a hint. |
| `LLU_REGION` | `eu` | server region, see *Server region* |
| `GLUCOSE_UNIT` | `mgdl` | display unit: `mgdl` or `mmol`, see *Units* |
| `GLUCOSE_LOW` / `GLUCOSE_HIGH` | `70` / `180` (`3.9` / `10.0` in mmol) | thresholds for colours and alerts, in the selected unit |
| `MENUBAR_STYLE` | `text` | menu bar as `text` or as a drawn `image`, see *Menu bar as an image* |
| `STATS_ENABLED` | `1` | the *Last 24 h* submenu |
| `GMI_ENABLED` | `1` | the *GMI (est. A1C)* submenu |
| `ALERT_LOW_ON` / `ALERT_HIGH_ON` | `1` / `0` | threshold alerts |
| `ALERT_NODATA_MIN` | `20` | no-data alert after N minutes (0 = off); never lower than `STALE_MIN` (raised automatically) |
| `ALERT_REPEAT_MIN`, `ALERT_HYST` | `15`, `5` (`0.3` in mmol) | alert repeat interval (min), hysteresis (selected unit) |
| `STALE_MIN` | `10` | minutes after which a reading is stale (`⚠️`) |
| `LOG_ENABLED`, `LOG_DIR` | `1`, *(default dir)* | CSV logging |
| `LOG_BACKFILL_MIN` | `20` | fill log gaps longer than N minutes from the server history (0 = off) |
| `LLU_CLIENT_VERSION` | `4.16.0` | LibreLinkUp app version sent to the API; raised automatically when the server demands a newer one |
| `LANG_CODE` | *(auto)* | language |

Invalid values (non-numbers, numbers longer than 5 digits, unknown region or language) are replaced by the defaults.
**Mistakes in the config are shown in the dropdown**, in a `⚠️ Configuration warnings (N)` submenu, so a typo is not silent:
unknown keys (e.g. `GLUCOSE_LOWW`), lines that are not `KEY=value`, invalid values (with the default used instead),
`ALERT_NODATA_MIN` raised to `STALE_MIN`, and `GLUCOSE_LOW` not lower than `GLUCOSE_HIGH`.

### 1. E-mail address

Set `LLU_EMAIL` in `~/.cgm-librelinkup-swiftbar/config`.

### 2. Password in Keychain

Store the password in the Keychain. The service name must be `librelinkup` and the account must be the same
e-mail as in the `LLU_EMAIL` setting:

```bash
security add-generic-password -s librelinkup -a "your-address@example.com" -w
```

The command prompts for the password, so it does not end up in your shell history.
On first run macOS may ask whether `security` may access the item; choose *Always Allow*.

To change the password later:

```bash
security add-generic-password -U -s librelinkup -a "your-address@example.com" -w
```

### 3. Server region

Set `LLU_REGION` in the config file (default `eu`):

| `LLU_REGION` | Region | Host |
|---|---|---|
| `eu` | Europe (most countries, incl. Poland) | `api-eu.libreview.io` |
| `eu2` | Europe 2 | `api-eu2.libreview.io` |
| `de` | Germany | `api-de.libreview.io` |
| `fr` | France | `api-fr.libreview.io` |
| `us` | USA | `api-us.libreview.io` |
| `ca` | Canada | `api-ca.libreview.io` |
| `au` | Australia | `api-au.libreview.io` |
| `ap` | Asia-Pacific | `api-ap.libreview.io` |
| `jp` | Japan | `api-jp.libreview.io` |
| `ae` | Middle East | `api-ae.libreview.io` |
| `la` | Latin America | `api-la.libreview.io` |

### 4. Language

Setting `LANG_CODE`: empty = auto (first macOS preferred language), or `en`, `pl`, ...

Texts live in `i18n/<code>.lang` (searched next to the script, then in `~/.cgm-librelinkup-swiftbar/i18n`).
**Do not put `i18n` in the SwiftBar plugin folder**: SwiftBar lists every file
there as a plugin. Alternatively, symlink the script from a clone instead of copying it
(`ln -s "$PWD/cgm-librelinkup-swiftbar.1m.sh" ~/SwiftBar/`); `i18n` is then found in the clone.
If the language has no file, English is used; missing keys fall back to English.
Language files are only *parsed* (lines `T_KEY="text"`), never executed, so a third-party translation cannot run code
(a `|` in a text is dropped, since SwiftBar would treat it as a menu parameter).
To add a language, copy `i18n/en.lang` to `i18n/<code>.lang` and translate the values
(`{n}`, `{h}`, `{m}` are placeholders for numbers).

### 5. Logging

Every fresh reading is appended to a daily CSV file `dd-mm-yyyy.log`, e.g. `16-12-2026.log` (created automatically **outside** the SwiftBar plugin folder, so writes do not disturb SwiftBar):

```csv
date,time,value_mg_dl
2026-12-16,08:52,142
```

`date` and `time` are the local time of the measurement (not of the refresh), so the same reading is never
written twice. The "last known" reading shown while offline is not logged. The files are mode `600`; it is health data.

Default location: `~/.cgm-librelinkup-swiftbar/log`.

Config keys: `LOG_ENABLED` (1/0) and `LOG_DIR` (empty = the default location above, or e.g. `/Users/you/cgm-log`).

**Gap filling (`LOG_BACKFILL_MIN`).** If the Mac was off or offline, the log would have a hole. When a fresh reading
arrives and the last logged one is at least `LOG_BACKFILL_MIN` minutes older (default 20), the plugin asks the server
for its history (`/llu/connections/<patientId>/graph`, about the last 12 hours) and adds the missing points before the
current one. Server history has a **15-minute resolution**, so the filled part is coarser than the minute-by-minute log.
On the very first run with an empty log folder the same history is loaded (about 12 hours). If logs already exist but
the marker file `cache/logged` is missing, nothing is filled, to avoid duplicates.

### 6. Alerts

Config keys (see the table above): `GLUCOSE_LOW` (below = red and low alert), `GLUCOSE_HIGH` (above = orange and high
alert), `ALERT_LOW_ON`, `ALERT_HIGH_ON` (off by default), `ALERT_NODATA_MIN` (0 disables), `ALERT_HYST` (re-arm
only after the value moves this far back from the threshold), `ALERT_REPEAT_MIN` (repeat while the condition lasts).

| Alert | Fires when | Re-arms when |
|---|---|---|
| Low | fresh reading `< GLUCOSE_LOW` | reading `>= GLUCOSE_LOW + ALERT_HYST` |
| High | fresh reading `> GLUCOSE_HIGH` | reading `<= GLUCOSE_HIGH - ALERT_HYST` |
| No data | last known reading is `>= ALERT_NODATA_MIN` minutes old (offline, or the sensor/sharing went quiet) | a fresh reading arrives |

A critical-style macOS dialog with a sound appears (auto-dismissed after 10 minutes). If the dialog cannot be shown (e.g. macOS denied the permission), a regular macOS notification with the same text is used instead; if even that fails, the alert is not marked as sent, so the next refresh tries again instead of staying silent for `ALERT_REPEAT_MIN` minutes. Low and high alerts use
**fresh** readings only, never offline or stale data. The "no data" alert covers exactly that gap, so a lost
sensor or connection is not silent. State is kept in `~/.cgm-librelinkup-swiftbar/cache/alert.{low,high,nodata}`.
Texts are in `i18n/*.lang` (`T_ALERT_*`). macOS may ask once to let SwiftBar control
System Events / show notifications, so allow it.

> The alert depends on your Mac, SwiftBar and the internet. It does **not** replace the alarms of the
> FreeStyle Libre app or reader.

### 7. Advanced

Edit in the script:

| Setting | Default | Meaning |
|---|---|---|
| `LOGIN_BACKOFF_MIN` | `10` | pause (minutes) before another sign-in attempt after the server rejected one |

## How it works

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

### Units

`GLUCOSE_UNIT=mmol` shows mmol/L (one decimal) in the menu bar, the dropdown, alerts and statistics. Thresholds
(`GLUCOSE_LOW`, `GLUCOSE_HIGH`, `ALERT_HYST`) are then entered in mmol/L as well, e.g. `GLUCOSE_LOW=3.9`
(1 mmol/L = 18.018 mg/dL). Internally the plugin always works in mg/dL, and **the CSV logs stay in mg/dL**
(`value_mg_dl`), so switching units never changes stored data. Mixing units in the config (e.g. `70` while in mmol
mode) is flagged by the *GLUCOSE_LOW should be lower than GLUCOSE_HIGH* warning.

### Menu bar as an image

`MENUBAR_STYLE=image` draws the value as a small picture instead of text. The main reason is **Bartender** (and similar
menu bar managers): they tend to hide a status item whose title changes every minute, while an image-only item has
no changing title. Whether this helps depends on how your menu bar manager identifies items, so it is opt-in; switch
back with `MENUBAR_STYLE=text`.

- The picture is drawn with AppKit through `osascript -l JavaScript` (nothing to install), 2x for retina, using the
  menu bar's monospaced-digit font. Text goes to `osascript` only as an argument.
- Normal and stale/offline states are **template images** (macOS tints them for light and dark menu bars; stale/offline
  is drawn lighter). Low and high readings are **coloured** red and orange (coloured images do not adapt to the menu bar).
- Images are cached in `cache/img/` (one tiny file per value/arrow/colour/age), so drawing (~0.1 s) happens only for a
  new combination. The folder can be deleted at any time.
- In image mode the first dropdown line repeats the reading as text (`64 mg/dL ↘`), for readability and screen readers.
- If drawing fails, the plugin falls back to the normal text title.

### Menu

```
148 →                                   <- menu bar
─────────────────────────────────────
Measured: 15-12-2026 13:07:05 (just now)
Change: +4 mg/dL in 1 min               <- vs the previous reading (1-30 min apart)
📊 Last 24 h  ▂▅▂···········▃           <- submenu, hourly averages
  Readings: 1390
  Min / max: 62 / 241 mg/dL
  Average: 128 mg/dL
  In range (70–180 mg/dL): 74%
  Below: 6%   Above: 20%
🩸 GMI (est. A1C): 6.9% (14 d)          <- submenu, estimated HbA1c
  14 days: 6.9% (mean 148 mg/dL, data 92%)
  30 days: 7.0% (mean 151 mg/dL, data 88%)
  90 days: not enough data (41% coverage)
  Estimate, not a lab result. Needs 70%+ data coverage   <- click: opens the ADA A1C page in the browser
─────────────────────────────────────
⚠️ Configuration warnings (2)          <- only when the config has problems
  Config: unknown setting BOGUS (ignored)
  Config: invalid value of GLUCOSE_LOW ('abc'), using default 70
Tools
  Open configuration                    <- opens the config file in a text editor (creates it if missing)
  Open log folder                       <- Finder, only when logging is on and the folder exists
  Forget session and sign in again      <- removes the token and the sign-in pause (when present)
  Refresh now
  About / documentation
```

**Change** compares the reading with the previous *different* one (kept in `cache/delta`), shown when they are 1-30
minutes apart; the offline view keeps the last known change.

**Last 24 h** is computed from the CSV log (today's and yesterday's file), so it needs logging (`LOG_ENABLED=1`) and
shows up once there are at least 2 readings. The chart has one character per clock hour (average of that hour), on a
fixed scale of 40-300 mg/dL from `▁` to `█`; `·` means no data in that hour. The percentages are the share of readings
below, within and above `GLUCOSE_LOW`..`GLUCOSE_HIGH`. Because gap filling (`LOG_BACKFILL_MIN`) adds 15-minute points,
statistics weigh every logged reading equally rather than every minute.

### GMI (estimated A1C)

The **Glucose Management Indicator** estimates HbA1c from CGM data:

```
GMI (%) = 3.31 + 0.02392 × mean glucose (mg/dL)        (Bergenstal et al., Diabetes Care 2018)
```

It is computed from the CSV log for the last **14, 30 and 90 days**:

- The mean is the average of the **hourly means**, so every hour counts once, no matter how many readings it has
  (minute-by-minute entries and the 15-minute points from gap filling are weighted equally).
- **Coverage** is the share of hours in the window that have any data. A value is shown only at **70% coverage or
  more** (the international consensus asks for at least 14 days with 70% of the time covered); otherwise the row says
  *not enough data* with the coverage. The header of the submenu shows the first reliable window.
- The result is cached in `cache/gmi` and recomputed at most once an hour, so it costs nothing on most refreshes.
  It needs logging (`LOG_ENABLED=1`) and a long enough log history; right after installing it will say "not enough
  data" for two weeks.

**This is an estimate, not a lab result.** For many people GMI differs from laboratory HbA1c by half a percentage
point or more in either direction. Do not use it for treatment decisions.

The footer is also shown on error screens (no e-mail, no data), where the tools are most useful. Entries that work on
files (config, logs, session) appear only when the paths contain nothing but letters, digits and `._/~+@-`, because
they are passed to SwiftBar's `shell=` without quoting. Texts are in `i18n/*.lang` (`T_TOOLS`, `T_TOOL_*`, `T_CFG_*`).

### Performance

Requests use `--connect-timeout 5` (and a 15 s total limit), so a hung network does not freeze the menu for long.

The script runs every minute, so it avoids spawning processes: one `curl`, two `jq` calls (one to extract the
reading, one to split its fields) and two `date` calls. Everything else uses bash built-ins. The timestamp is parsed
in bash, the language is detected once and cached in `~/.cgm-librelinkup-swiftbar/cache/lang` (re-detected when the macOS global
preferences change), the account hash is computed at sign-in and stored with the token, and CSV de-duplication uses a
marker file instead of reading the log. A run takes roughly a third of the time of earlier versions.

Files in `~/.cgm-librelinkup-swiftbar/cache/`: `token`, `last` (last reading), `lang`, `logged`, `region`,
`loginfail`, `alert.{low,high,nodata}`.

### Upgrading from older versions

Files used to live in `~/.cache/librelinkup*`, `~/.config/librelinkup.conf` and `~/.local/share/librelinkup/`:

```bash
d=~/.cgm-librelinkup-swiftbar; mkdir -m 700 -p $d/cache
mv ~/.config/librelinkup.conf $d/config 2>/dev/null
mv ~/.cache/librelinkup $d/cache/token 2>/dev/null
for n in last lang logged region loginfail; do mv ~/.cache/librelinkup-$n $d/cache/$n 2>/dev/null; done
rm -f ~/.cache/librelinkup-alert.*          # alert state is simply rebuilt
mv ~/.local/share/librelinkup/log $d/log 2>/dev/null
rm -r ~/.local/share/librelinkup; cp -r i18n $d/
```
Missing files are harmless: the plugin recreates them.

## Troubleshooting

| Symptom | What to check |
|---|---|
| The dropdown shows a **red reason line** under the offline / "No data" message | It names the cause. See the table below. |
| `🩸 ?` and "No data / login error" (shown in your language, see `i18n/`) | Keychain password (`security find-generic-password -s librelinkup -a "your-address@example.com" -w`), the `LLU_EMAIL` setting, `LLU_REGION`, internet connection. A hint to set the e-mail means `LLU_EMAIL` is empty. |
| SwiftBar shows a plugin error | That the script is executable (`chmod +x`). Run it in a terminal: `~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh`. The exit code must be `0`. |
| `jq: command not found` | The script already prepends `/opt/homebrew/bin` and `/usr/local/bin` to `PATH`. If `jq` lives elsewhere, add its directory to the `export PATH=…` line near the top. |
| Constant `⚠️` with "age unknown" | The age could not be parsed. Inspect the reading: `jq '.data[0].glucoseMeasurement'` on the API response. `FactoryTimestamp` should look like `MM/DD/YYYY H:MM:SS AM/PM`. (The plugin parses it itself, in pure bash, so the macOS region settings do not matter.) |
| `⚠️` although the sensor works | Check whether the LibreLinkUp phone app also shows no fresh data. If so, the problem is the sensor or sharing, not the plugin. |
| Sign-in stopped working after a while | The API may reject an outdated client version. The plugin learns the required version from the server's reply (`data.minimumVersion`) and stores it in `cache/client_version`; you can also set `LLU_CLIENT_VERSION` (the version shown in the LibreLinkUp app). Delete `cache/client_version` to forget a learned value. The account or region may also have changed. |
| Account locked after many failures | After a rejected sign-in the plugin retries only every 10 minutes (`LOGIN_BACKOFF_MIN`). Fix the Keychain password, then `rm ~/.cgm-librelinkup-swiftbar/cache/loginfail` to retry immediately. |

**Reason lines** (shown in your language, texts `T_ERR_*` in `i18n/`):

| Message | Meaning / fix |
|---|---|
| Password not found in the macOS Keychain | Add it: `security add-generic-password -s librelinkup -a "<LLU_EMAIL>" -w`. |
| Sign-in rejected by the server (HTTP …) | Wrong e-mail, password or region (or a temporary lock). The plugin pauses sign-in for `LOGIN_BACKOFF_MIN` minutes; the message shows when the next attempt is. |
| Accept the new terms of use / privacy policy | Open the LibreLinkUp app on the phone and accept them; the plugin cannot do that for you. |
| Cannot reach the LibreLinkUp server | No internet or the service is down. The last known reading is shown as `⚠️offline`. |
| Too many requests (HTTP 429) / server error (HTTP 5xx) | Temporary API problem, the plugin just keeps showing the last reading and tries again next minute. |
| The account follows nobody | Accept the invitation in the LibreLinkUp app (see *LibreLinkUp account*). |

**Region redirect:** if the server says the account lives in another region, the plugin signs in there
automatically and remembers it in `~/.cgm-librelinkup-swiftbar/cache/region` (valid as long as `LLU_REGION` is unchanged). Delete
that file after changing accounts.

To force a fresh sign-in (e.g. after switching accounts):

```bash
rm ~/.cgm-librelinkup-swiftbar/cache/token
```

## Security notes

- The API response is untrusted: the reading time shown in the menu is formatted by the plugin from the parsed UTC
  timestamp, never copied from the response (a `|` in it could inject SwiftBar parameters such as `shell=`).
- The password lives in the Keychain and is handed to `jq` via an environment variable and to `curl` via stdin,
  so it is not visible in `ps`. The session token is not passed in `curl` arguments either: the `Authorization`
  header is given through curl's config input (`-K`, a file descriptor), so it does not show up in `ps` for the
  fraction of a second a request takes. Tokens with unexpected characters are never used or stored.
- The session token in `~/.cgm-librelinkup-swiftbar/cache/token` is `600`. Anyone who can read it can fetch your data until it expires.
- Your e-mail address is kept in `~/.cgm-librelinkup-swiftbar/config`, not in the script, so it is not committed with the code.

## Known limitations

- Only the first connection (`data[0]`) is used. With several followed people it shows whoever comes first.
- New terms of use / privacy policy cannot be accepted by the plugin (on purpose). The menu tells you to accept
  them once in the LibreLinkUp app.
- Without any connection **and** without a previously saved reading the menu bar shows `🩸 ?`.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

BSD 2-Clause, see [LICENSE](LICENSE).
