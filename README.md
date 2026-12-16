# cgm-librelinkup-swiftbar

Tiny SwiftBar plugin, showing your glucose level in the menu.

```
112 →                                  <- menu bar: value (mg/dL) and trend arrow
─────────────────────────────────────
Measured: 15-12-2026 13:07:05 (3 min ago)
```

> **Disclaimer:** this project uses the unofficial LibreLinkUp API and is not affiliated with Abbott.
> It is **not a medical device** and must not replace the official FreeStyle Libre app or reader
> for treatment decisions. The API may change without notice.

## Features

- Current glucose value in mg/dL with a trend arrow (`↓ ↘ → ↗ ↑`).
- Colour: **red** below 70 mg/dL, **orange** above 180 mg/dL.
- Stale-data warning: if the last reading is older than 10 minutes, its age is shown in the menu bar
  (e.g. `⚠️12m`) and the dropdown says the data may be outdated.
- Password stored in the macOS **Keychain**, never in a file, and never passed in process arguments (`ps`).
- Session token cached in `~/.cache/librelinkup` (mode `600`) and renewed automatically.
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
   mkdir -p ~/.local/share/librelinkup && cp -r cgm-librelinkup-swiftbar/i18n ~/.local/share/librelinkup/
   chmod +x ~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh
   ```
   The `.1m.` part of the file name sets the refresh interval to 1 minute (`.30s.`, `.5m.` also work).
   There is little point polling more often than once a minute.
4. Create the config file (below) with at least your e-mail, store the password in the Keychain, then choose
   *Refresh All* in SwiftBar:
   ```bash
   mkdir -p ~/.config
   cp cgm-librelinkup-swiftbar/librelinkup.conf.example ~/.config/librelinkup.conf
   open -e ~/.config/librelinkup.conf     # set LLU_EMAIL
   ```

## Configuration

Settings live in **`~/.config/librelinkup.conf`**, outside the script and the repository, so nothing personal is
committed with the code. See [librelinkup.conf.example](librelinkup.conf.example) for a ready template.

- Format: one `KEY=value` per line, `#` starts a comment line (no inline comments), quotes around values are optional.
- The file is parsed, not executed, and only the keys listed below are read.
- Environment variables of the same name override the file (handy in a terminal:
  `LLU_EMAIL=you@example.com ./cgm-librelinkup-swiftbar.1m.sh`). `LLU_CONFIG=/path/file.conf` selects another file.
- Without the file, defaults apply and the menu shows a hint to set `LLU_EMAIL`.

| Setting (variable) | Default | Meaning |
|---|---|---|
| `LLU_EMAIL` | *(empty)* | LibreLinkUp account e-mail. **Required**: until set, the menu shows a hint. |
| `LLU_REGION` | `eu` | server region, see *Server region* |
| `GLUCOSE_LOW` / `GLUCOSE_HIGH` | `70` / `180` | mg/dL thresholds for colours and alerts |
| `ALERT_LOW_ON` / `ALERT_HIGH_ON` | `1` / `0` | threshold alerts |
| `ALERT_NODATA_MIN` | `20` | no-data alert after N minutes (0 = off); never lower than `STALE_MIN` (raised automatically) |
| `ALERT_REPEAT_MIN`, `ALERT_HYST` | `15`, `5` | alert repeat interval, hysteresis (mg/dL) |
| `STALE_MIN` | `10` | minutes after which a reading is stale (`⚠️`) |
| `LOG_ENABLED`, `LOG_DIR` | `1`, *(default dir)* | CSV logging |
| `LANG_CODE` | *(auto)* | language |

Invalid values (non-numbers, unknown region) are ignored and replaced by the defaults.

### 1. E-mail address

Set `LLU_EMAIL` in `~/.config/librelinkup.conf`.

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

Texts live in `i18n/<code>.lang` (searched next to the script, then in `$SWIFTBAR_PLUGIN_DATA_PATH/i18n`, then in
`~/.local/share/librelinkup/i18n`). **Do not put `i18n` in the SwiftBar plugin folder**: SwiftBar lists every file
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

Default location: `$SWIFTBAR_PLUGIN_DATA_PATH/log` (provided by SwiftBar), or `~/.local/share/librelinkup/log`
when that variable is not set. Logs from older versions (`log/` next to the script) are not moved automatically.

Config keys: `LOG_ENABLED` (1/0) and `LOG_DIR` (empty = the default location above, or e.g. `/Users/you/cgm-log`).

### 6. Alerts

Config keys (see the table above): `GLUCOSE_LOW` (below = red and low alert), `GLUCOSE_HIGH` (above = orange and high
alert), `ALERT_LOW_ON`, `ALERT_HIGH_ON` (off by default), `ALERT_NODATA_MIN` (0 disables), `ALERT_HYST` (re-arm
only after the value moves this far back from the threshold), `ALERT_REPEAT_MIN` (repeat while the condition lasts).

| Alert | Fires when | Re-arms when |
|---|---|---|
| Low | fresh reading `< GLUCOSE_LOW` | reading `>= GLUCOSE_LOW + ALERT_HYST` |
| High | fresh reading `> GLUCOSE_HIGH` | reading `<= GLUCOSE_HIGH - ALERT_HYST` |
| No data | last known reading is `>= ALERT_NODATA_MIN` minutes old (offline, or the sensor/sharing went quiet) | a fresh reading arrives |

A critical-style macOS dialog with a sound appears (auto-dismissed after 10 minutes). Low and high alerts use
**fresh** readings only, never offline or stale data. The "no data" alert covers exactly that gap, so a lost
sensor or connection is not silent. State is kept in `~/.cache/librelinkup-alert.{low,high,nodata}`.
Texts are in `i18n/*.lang` (`T_ALERT_*`). macOS may ask once to let SwiftBar control
System Events / show notifications, so allow it.

> The alert depends on your Mac, SwiftBar and the internet. It does **not** replace the alarms of the
> FreeStyle Libre app or reader.

### 7. Advanced

Edit in the script:

| Setting | Default | Meaning |
|---|---|---|
| `LOGIN_BACKOFF_MIN` | `10` | pause (minutes) before another sign-in attempt after the server rejected one |
| `version` in the `H` headers | `4.16.0` | client version sent to the API (see Troubleshooting) |

## How it works

1. Reads the token from `~/.cache/librelinkup` and calls `/llu/connections`.
2. Signs in again (`/llu/auth/login`, password from the Keychain, new token cached; follows a region redirect and
   stops with a hint when new terms must be accepted) **only** when there is no
   token or the server rejected it (HTTP 401/403). Network errors, 5xx or 429 do not trigger a sign-in: the last
   known reading is shown instead. After a rejected sign-in the plugin waits `LOGIN_BACKOFF_MIN` minutes
   (state in `~/.cache/librelinkup-loginfail`) before trying again.
3. Takes the latest reading from the first connection (`data[0]`) and computes its age from the UTC
   `FactoryTimestamp` field.
4. Saves each valid reading to `~/.cache/librelinkup-last`; if the API cannot be reached, shows it marked `⚠️offline`.
5. Appends the reading to the CSV log and shows an alert if the value is out of range or data has stopped arriving.
6. Loads texts from `i18n/<lang>.lang` (English fallback).
7. Prints SwiftBar output: first line is the menu bar item, everything after `---` is the dropdown.

## Troubleshooting

| Symptom | What to check |
|---|---|
| The dropdown shows a **red reason line** under the offline / "No data" message | It names the cause. See the table below. |
| `🩸 ?` and "No data / login error" (shown in your language, see `i18n/`) | Keychain password (`security find-generic-password -s librelinkup -a "your-address@example.com" -w`), the `LLU_EMAIL` setting, `LLU_REGION`, internet connection. A hint to set the e-mail means `LLU_EMAIL` is empty. |
| SwiftBar shows a plugin error | That the script is executable (`chmod +x`). Run it in a terminal: `~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh`. The exit code must be `0`. |
| `jq: command not found` | The script already prepends `/opt/homebrew/bin` and `/usr/local/bin` to `PATH`. If `jq` lives elsewhere, add its directory to the `export PATH=…` line near the top. |
| Constant `⚠️` with "age unknown" | The age could not be parsed. Inspect the reading: `jq '.data[0].glucoseMeasurement'` on the API response. `FactoryTimestamp` should look like `MM/DD/YYYY H:MM:SS AM/PM`. (The plugin parses it with `LC_ALL=C`, so the macOS region settings do not matter.) |
| `⚠️` although the sensor works | Check whether the LibreLinkUp phone app also shows no fresh data. If so, the problem is the sensor or sharing, not the plugin. |
| Sign-in stopped working after a while | The API may reject an outdated client version: raise `version` in the `H` headers (current value can be found in the LibreLinkUp app). The account or region may also have changed. |
| Account locked after many failures | After a rejected sign-in the plugin retries only every 10 minutes (`LOGIN_BACKOFF_MIN`). Fix the Keychain password, then `rm ~/.cache/librelinkup-loginfail` to retry immediately. |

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
automatically and remembers it in `~/.cache/librelinkup-region` (valid as long as `LLU_REGION` is unchanged). Delete
that file after changing accounts.

To force a fresh sign-in (e.g. after switching accounts):

```bash
rm ~/.cache/librelinkup
```

## Security notes

- The API response is untrusted: the reading time shown in the menu is formatted by the plugin from the parsed UTC
  timestamp, never copied from the response (a `|` in it could inject SwiftBar parameters such as `shell=`).
- The password lives in the Keychain and is handed to `jq` via an environment variable and to `curl` via stdin,
  so it is not visible in `ps`.
- The session token in `~/.cache/librelinkup` is `600`. Anyone who can read it can fetch your data until it expires.
- Your e-mail address is kept in `~/.config/librelinkup.conf`, not in the script, so it is not committed with the code.

## Known limitations

- Only the first connection (`data[0]`) is used. With several followed people it shows whoever comes first.
- mg/dL only.
- New terms of use / privacy policy cannot be accepted by the plugin (on purpose). The menu tells you to accept
  them once in the LibreLinkUp app.
- Without any connection **and** without a previously saved reading the menu bar shows `🩸 ?`.

## License

BSD 2-Clause, see [LICENSE](LICENSE).
