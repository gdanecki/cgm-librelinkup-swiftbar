# cgm-librelinkup-swiftbar

Tiny SwiftBar plugin, showing your glucose level in the menu.

```
112 →                                  <- menu bar: value (mg/dL) and trend arrow
─────────────────────────────────────
Measured: 12/15/2026 1:07:05 PM (3 min ago)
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
- Low-glucose alert: a system dialog with a sound when a fresh reading drops below a threshold (see *Alerts* below).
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
4. Configure the plugin (below), then choose *Refresh All* in SwiftBar.

## Configuration

### 1. E-mail address

Set the LibreLinkUp account e-mail in the script:

```bash
EMAIL="your-address@example.com"
```

### 2. Password in Keychain

Store the password in the Keychain. The service name must be `librelinkup` and the account must be the same
e-mail as in the script:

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

By default the plugin talks to the European server:

```bash
API="https://api-eu.libreview.io"
```

If your account lives in another region, replace it with one of:

| Region | Host |
|---|---|
| Europe (most countries, incl. Poland) | `api-eu.libreview.io` |
| Europe 2 | `api-eu2.libreview.io` |
| Germany | `api-de.libreview.io` |
| France | `api-fr.libreview.io` |
| USA | `api-us.libreview.io` |
| Canada | `api-ca.libreview.io` |
| Australia | `api-au.libreview.io` |
| Asia-Pacific | `api-ap.libreview.io` |
| Japan | `api-jp.libreview.io` |
| Middle East | `api-ae.libreview.io` |
| Latin America | `api-la.libreview.io` |

### 4. Language

```bash
LANG_CODE=""   # "" = auto (first macOS preferred language), or "en", "pl", ...
```

Texts live in `i18n/<code>.lang` (searched next to the script, then in `$SWIFTBAR_PLUGIN_DATA_PATH/i18n`, then in
`~/.local/share/librelinkup/i18n`). **Do not put `i18n` in the SwiftBar plugin folder**: SwiftBar lists every file
there as a plugin. Alternatively, symlink the script from a clone instead of copying it
(`ln -s "$PWD/cgm-librelinkup-swiftbar.1m.sh" ~/SwiftBar/`); `i18n` is then found in the clone.
If the language has no file, English is used; missing keys fall back to English.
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

```bash
LOG_DIR=""                  # disable logging
LOG_DIR="$HOME/cgm-log"     # or choose another folder (default: see below)
```

### 6. Low-glucose alert

```bash
ALERT_LOW=70           # alert when a reading is below this (mg/dL); 0 disables
ALERT_HYST=5           # re-arm only after the value rises to ALERT_LOW + ALERT_HYST
ALERT_REPEAT_MIN=15    # repeat the alert this often while glucose stays low
```

A critical-style macOS dialog with a sound appears (auto-dismissed after 10 minutes). It is shown only for
**fresh** readings, so never offline and never for stale data. State is kept in `~/.cache/librelinkup-alert`.
Texts are in `i18n/*.lang` (`T_ALERT_TITLE`, `T_ALERT_MSG`). macOS may ask once to let SwiftBar control
System Events / show notifications, so allow it.

> The alert depends on your Mac, SwiftBar and the internet. It does **not** replace the alarms of the
> FreeStyle Libre app or reader.

### 7. Optional settings

Edit in the script:

| Setting | Default | Meaning |
|---|---|---|
| `STALE_MIN` | `10` | minutes after which a reading is considered stale (`⚠️`) |
| colour thresholds | `70` / `180` | the `(( val < 70 ))` and `(( val > 180 ))` lines |
| `version` in the `H` headers | `4.16.0` | client version sent to the API (see Troubleshooting) |

## How it works

1. Reads the token from `~/.cache/librelinkup` and calls `/llu/connections`.
2. If the response has no reading (no token, or it expired), signs in again (`/llu/auth/login`) using the
   password from the Keychain and caches the new token.
3. Takes the latest reading from the first connection (`data[0]`) and computes its age from the UTC
   `FactoryTimestamp` field.
4. Saves each valid reading to `~/.cache/librelinkup-last`; if the API cannot be reached, shows it marked `⚠️offline`.
5. Appends the reading to the CSV log and, if the value is low, shows the alert.
6. Loads texts from `i18n/<lang>.lang` (English fallback).
7. Prints SwiftBar output: first line is the menu bar item, everything after `---` is the dropdown.

## Troubleshooting

| Symptom | What to check |
|---|---|
| `🩸 ?` and "No data / login error" (shown in your language, see `i18n/`) | Keychain password (`security find-generic-password -s librelinkup -a "your-address@example.com" -w`), the `EMAIL` value, the region in `API`, internet connection. |
| SwiftBar shows a plugin error | That the script is executable (`chmod +x`). Run it in a terminal: `~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh`. The exit code must be `0`. |
| `jq: command not found` | SwiftBar may run with a limited `PATH`. Add `export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"` near the top of the script. |
| Constant `⚠️` with "age unknown" | The age could not be parsed. Inspect the reading: `jq '.data[0].glucoseMeasurement'` on the API response. `FactoryTimestamp` should look like `MM/DD/YYYY H:MM:SS AM/PM`. |
| `⚠️` although the sensor works | Check whether the LibreLinkUp phone app also shows no fresh data. If so, the problem is the sensor or sharing, not the plugin. |
| Sign-in stopped working after a while | The API may reject an outdated client version: raise `version` in the `H` headers (current value can be found in the LibreLinkUp app). The account or region may also have changed. |
| Account locked after many failures | While sign-in fails the plugin retries every minute. Fix the Keychain password and wait. |

To force a fresh sign-in (e.g. after switching accounts):

```bash
rm ~/.cache/librelinkup
```

## Security notes

- The password lives in the Keychain and is handed to `jq` via an environment variable and to `curl` via stdin,
  so it is not visible in `ps`.
- The session token in `~/.cache/librelinkup` is `600`. Anyone who can read it can fetch your data until it expires.
- The script contains your e-mail address in `EMAIL`. Do not commit a real address to a public repository.

## Known limitations

- Only the first connection (`data[0]`) is used. With several followed people it shows whoever comes first.
- mg/dL only.
- Region redirects returned by the API and new terms-of-use acceptance are not handled. In that case sign in once
  in the LibreLinkUp app and fix `API`.
- Without any connection **and** without a previously saved reading the menu bar shows `🩸 ?`.

## License

BSD 2-Clause, see [LICENSE](LICENSE).
