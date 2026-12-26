[← Back to the README](../README.md)

# Configuration

Contents: [Working directory](#working-directory) · [E-mail address](#e-mail-address) · [Password in the Keychain](#password-in-the-keychain) · [Server region](#server-region) · [Language](#language) · [Logging](#logging) · [Alerts](#alerts) · [Advanced](#advanced) · [Units](#units)

## Working directory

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

**The quickest way:** *Settings → Setup…* (also offered on the screen that asks for the e-mail address) asks in two dialogs for the e-mail address and the region, writes them to the config file (the other lines and comments of the file stay as they are) and, when the
Keychain has no password yet, opens Terminal at the secure prompt of `security`: the password is never typed into a dialog. `--setup` does the same from a terminal. Everything else (the unit, the language, the limits, the alerts, the sounds, the quiet hours, the goal) is chosen in the *Settings* and *Alerts* menus, which show the current values.

Settings live in **`~/.cgm-librelinkup-swiftbar/config`**, outside the script and the repository, so nothing personal is
committed with the code. See [config.example](../config.example) for a ready template.

- Format: one `KEY=value` per line, `#` starts a comment line (no inline comments), quotes around values are optional.
- The file is parsed, not executed, and only the keys listed below are read.
- Environment variables of the same name override the file (handy in a terminal:
  `LLU_EMAIL=you@example.com ./cgm-librelinkup-swiftbar.1m.sh`). `LLU_CONFIG=/path/file` selects another config file.
- Without the file, defaults apply and the menu shows a hint to set `LLU_EMAIL`.

| Setting (variable) | Default | Meaning |
|---|---|---|
| `LLU_EMAIL` | *(empty)* | LibreLinkUp account e-mail. **Required**: until set, the menu shows a hint. |
| `LLU_PATIENT` | *(empty = the first person)* | which person to show when the account follows several: a number or part of the name, see [Several people](menu.md#several-people-on-one-account) |
| `LLU_REGION` | `eu` | server region, see [Server region](#server-region) |
| `GLUCOSE_UNIT` | `mgdl` | display unit: `mgdl` or `mmol`, see [Units](#units); *Settings → Unit* changes it and rewrites the limits in the file in the new unit |
| `GLUCOSE_LOW` / `GLUCOSE_HIGH` | the app's target range, else `70` / `180` (`3.9` / `10.0` in mmol) | thresholds for colours and alerts, in the selected unit; when set here they win over the app; *Settings → Low limit / High limit* offers usual values |
| `ACCOUNT_TARGETS` | `1` | follow the target range set in the Libre app (`targetLow` / `targetHigh`), see [Alerts](#alerts) |
| `MENUBAR_CHART` | `1` | in the `image` style, a little chart of the last 24 hours in front of the value (needs logging); `0` = the value only. *Settings → Chart in the menu bar* switches it (■ / □) |
| `MENUBAR_STYLE` | `text` | menu bar as `text` or as a drawn `image`, see [Menu bar as an image](menu.md#menu-bar-as-an-image) |
| `STATS_ENABLED` | `1` | the *Last 24 h* submenu |
| `GMI_ENABLED` | `1` | the *A1C* (GMI) submenu |
| `ALERT_LOW_ON` / `ALERT_HIGH_ON` | `1` / `0` | threshold alerts |
| `ALERT_NODATA_ON` / `ALERT_NODATA_MIN` | `1` / `20` | no-data alert after N minutes (`ALERT_NODATA_MIN=0` or `ALERT_NODATA_ON=0` = off); never lower than `STALE_MIN` (raised automatically); *Alerts → No data* switches it (■ / □) |
| `ALERT_PREDICT_ON` / `ALERT_PREDICT_MIN` | `1` / `20` | predictive alerts: warn when the glucose is on course to reach the low threshold (or, with `ALERT_HIGH_ON`, the high one) within this many minutes (`ALERT_PREDICT_MIN=0` or `ALERT_PREDICT_ON=0` = off); *Alerts → Predicted low or high* switches it (■ / □) |
| `ALERT_RATE_ON` / `ALERT_RATE` | `1` / `3` mg/dL per minute (`0.2` mmol/L) | rapid-change alerts: a fall (with `ALERT_LOW_ON`) or a rise (with `ALERT_HIGH_ON`) of this many per minute or more, see [Alerts](#alerts) |
| `ALERT_POSTMEAL_ON` | `0` | the alert about a fast fall after a meal note; *Alerts → Fall after a meal* switches it (■ / □), see [Alerts](#alerts) |
| `ALERT_POSTMEAL_FALL` | `40` mg/dL | how far below the highest reading of the last 30 minutes the glucose must be for that alert, in your unit |
| `ALERT_SOUND_LOW` / `ALERT_SOUND_HIGH` / `ALERT_SOUND_URGENT` / `ALERT_SOUND` | `Basso` | the sound of a low alert (also the predicted low, the fall after a meal, the fast fall), of a high alert (also the predicted high, the long high, the fast rise), of a reading below 54 mg/dL (played three times) and of the other alerts; a system sound (`Basso`, `Blow`, `Bottle`, `Frog`, `Funk`, `Glass`, `Hero`, `Morse`, `Ping`, `Pop`, `Purr`, `Sosumi`, `Submarine`, `Tink`) or `none`; *Settings → Alert sounds* chooses them and plays a sample |
| `DAILY_SUMMARY_ON` / `DAILY_SUMMARY_HOUR` | `0` / `21` | in the evening, from this hour on, one notification about the day from the log: the time in range, the lowest and the highest reading and the number of lows (a day with fewer than 60 readings gets none; needs logging); *Settings → Daily summary* switches it (■ / □) |
| `UPDATE_CHECK_ON` | `0` | once a day ask GitHub (a plain request for the public page of the newest release: no e-mail address, no token, nothing about you) which version is the newest, and say in *Tools* when there is a newer one than yours; *Settings → Check for new versions* switches it (■ / □) |
| `SHORTCUT_ON` | `0` | every fresh reading is written to `latest.json` in the working directory and, with `SHORTCUT_NAME`, handed to that macOS Shortcut; *Settings → Send readings to Shortcuts* switches it (■ / □), see [Shortcuts and Apple Health](#shortcuts-and-apple-health) |
| `SHORTCUT_NAME` | empty | the name of the Shortcut to run with every new reading (empty = only the file is written; at most 80 characters, not starting with `-`) |
| `SENSOR_REPORT_ON` | `0` | after the first 72 hours of a new sensor, save the sensor change report to `report/archive` and say so in a notification; *Reports → Report after a sensor change* switches it (■ / □), see [Reports](reports.md#sensor-change-report) |
| `ALERT_STUCK_ON` | `1` | the alert about a sensor that does not change: the very same value in one new reading after another (it may be stuck or not measuring); *Alerts → Value not changing* switches it (■ / □), see [Alerts](#alerts) |
| `ALERT_STUCK_MIN` | `45` | how many minutes of the very same value it takes (at least 20 readings, and at least 20 minutes) |
| `ALERT_HIGH_LONG_MIN` | `120` | alert when the glucose has been above `GLUCOSE_HIGH` for this many minutes without a break (0 = off); independent of `ALERT_HIGH_ON`, see [Alerts](#alerts) |
| `ALERT_SENSOR_HOURS` | `24` | one alert per sensor when this many hours of its wear time are left (0 = off; needs `SENSOR_DAYS` above 0) |
| `ALERT_REPEAT_MIN`, `ALERT_HYST` | `15`, `5` (`0.3` in mmol) | alert repeat interval (min), hysteresis (selected unit); *Settings → Repeat alerts every* chooses the minutes |
| `STALE_MIN` | `10` | minutes after which a reading is stale (`⚠️`) |
| `SENSOR_DAYS` | `14` | sensor wear time in days for the *Sensor* line (0 hides it), see [menu](menu.md#sensor) |
| `TIR_TARGET` | `70` | your own goal for the time in range in per cent (0 = no goal); shown as a progress bar in *Last 24 h* and in the reports, see [Reports](reports.md#reports); *Settings → Goal for time in range* chooses it |
| `NOTE_RECENT` | `3` | how many of your last distinct notes appear in the *Recent* submenu of *Notes* as one-click notes (0 = none, at most 5) |
| `PDF_BROWSER` | empty | full path of a Chromium-based browser for *Reports → More… → Save as PDF* (empty = Chrome, Edge, Brave or Chromium from `/Applications`) |
| `NOTE_PRESETS` | `Meal;Insulin;Exercise` (translated) | one-click notes in the *Notes* menu, separated by `;` (up to 6, each up to 30 characters; empty = none), see [Notes](menu.md#notes) |
| `NARROW_LOW` / `NARROW_HIGH` | `80` / `140` mg/dL (`4.4` / `7.8` mmol/L) | the narrow range of the report (*time in narrow range*), in the selected unit |
| `TRAINING_LOW` | `100` mg/dL | the low alert limit during the training mode (*Alerts → Training → 1 hour / 2 hours*, or `--training MINUTES|off`), in your unit; `0` = the mode changes nothing; must be below `GLUCOSE_HIGH`; *Settings → Training limit* chooses it |
| `ALERT_LOW_NIGHT` / `ALERT_HIGH_NIGHT` | `0` / `0` | other low and high limits for the alerts and for the colour of the value during the night (`NIGHT_START`-`NIGHT_END`), in your unit; `0` = the same as by day. Reports and statistics keep the day limits. A night low limit must be below `GLUCOSE_HIGH`, a night high limit above `GLUCOSE_LOW`; *Settings → Night low limit / Night high limit* choose them |
| `QUIET_HOURS` | empty | quiet hours: the alerts are silent like during a snooze (a reading below 54 mg/dL still alerts); ranges `HH:MM-HH:MM` separated by `;`, up to four, a range may span midnight (`23:00-06:30`); while they last the menu says until when; *Settings → Quiet hours* offers usual ranges and *off* |
| `QUIET_HOURS_WEEKEND` | empty | quiet hours for Saturdays and Sundays instead of `QUIET_HOURS` (empty = the same); the day of the current time decides |
| `ACTIVITY_WORDS` | translated defaults | words (separated by `;`) that make a note an activity: a 💪 in front of it in the *Notes* menu and a tick under the report's daily profile; meals use `MEAL_WORDS` (🍎) |
| `INSULIN_WORDS` | translated defaults | words (separated by `;`) that put a 💉 in front of a note in the *Notes* menu (empty = none) |
| `NIGHT_START` / `NIGHT_END` | `0` / `6` | *Settings → Hours and repeating → Night hours* chooses them; the night of the report's *Night and day* table, in hours 0-23; it may span midnight (`22` / `6`), the day is the rest |
| `REPORT_AUTO` | `0` | `1` saves a report of the week on Sunday evening (from 18:00) and, in the first days of a month, a report of the month that has just ended, to `report/archive/` and says so in a notification; *Reports → Weekly and monthly report* switches it (■ / □); see [Saved reports](reports.md#saved-reports) |
| `REPORT_THEME` | `auto` | the look of the HTML reports: `auto` follows the system's light or dark appearance (through the browser), `light` or `dark` forces it; printing and the PDF are always light, see [Saved reports](reports.md#saved-reports) |
| `MEAL_WORDS` | `meal;lunch;dinner;breakfast;supper;snack` (translated) | notes containing one of these words (`;`-separated, case ignored) count as meals in the report's *After meals* section |
| `MEAL_WORDS_EXTRA` | empty | words (`;`-separated) that count as meals **in addition to** `MEAL_WORDS` (or to the list of your language); *Notes → More… → Count as a meal* adds them, so a change of language does not lose them |
| `LOG_ENABLED`, `LOG_DIR` | `1`, *(default dir)* | CSV logging |
| `LOG_BACKFILL_MIN` | `20` | fill log gaps longer than N minutes from the server history (0 = off) |
| `LLU_CLIENT_VERSION` | `4.16.0` | LibreLinkUp app version sent to the API; raised automatically when the server demands a newer one |
| `LANG_CODE` | *(auto)* | language: empty = automatic (the first language of macOS), or the code of an installed translation; *Settings → Language* lists the installed translations by their own names (the `T_LANG_NAME` line of each `.lang` file) with a check mark, and *Automatic* |

Invalid values (non-numbers, numbers longer than 5 digits, unknown region or language) are replaced by the defaults.
**Mistakes in the config are shown in the dropdown**, in a `⚠️ Configuration warnings (N)` submenu, so a typo is not silent:
unknown keys (e.g. `GLUCOSE_LOWW`), lines that are not `KEY=value`, invalid values (with the default used instead),
`ALERT_NODATA_MIN` raised to `STALE_MIN`, and `GLUCOSE_LOW` not lower than `GLUCOSE_HIGH`.

## E-mail address

Set `LLU_EMAIL` in `~/.cgm-librelinkup-swiftbar/config`.

## Password in the Keychain

Store the password in the Keychain (`./install.sh` offers to do this for you). The service name must be `librelinkup` and the account must be the same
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

## Server region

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

## Language

Setting `LANG_CODE`: empty = auto (first macOS preferred language), or `en`, `pl`, ...

Texts live in `i18n/<code>.lang` (searched next to the script, then in `~/.cgm-librelinkup-swiftbar/i18n`).
**Do not put `i18n` in the SwiftBar plugin folder**: SwiftBar lists every file
there as a plugin. Alternatively, symlink the script from a clone instead of copying it
(`ln -s "$PWD/cgm-librelinkup-swiftbar.1m.sh" ~/SwiftBar/`); `i18n` is then found in the clone.
If the language has no file, English is used; missing keys fall back to English.
Language files are only *parsed* (lines `T_KEY="text"`), never executed, so a third-party translation cannot run code
(a `|` in a text is dropped, since SwiftBar would treat it as a menu parameter).
To add a language, copy `i18n/en.lang` to `i18n/<code>.lang`, set `T_LANG_NAME` to the name of the language in that language (it is what *Settings → Language* shows) and translate the values
(`{n}`, `{h}`, `{m}` are placeholders for numbers).

**English is built into the script**, so the menu is complete even when the `i18n/` folder cannot be found (a script copied
without its folder, a broken install). Only the other languages need the files; if your language is not English and the
folder is missing, the plugin shows English plus a *Translations folder (i18n/) not found* warning. `i18n/en.lang` stays
the one place to edit the English texts: after changing it run `tools/build.sh` to refresh the copy inside the
script (`tools/build.sh --check` verifies it, handy for CI or a pre-commit hook).

## Logging

Every fresh reading is appended to a daily CSV file `dd-mm-yyyy.log`, e.g. `16-12-2026.log` (created automatically **outside** the SwiftBar plugin folder, so writes do not disturb SwiftBar):

```csv
date,time,value_mg_dl,trend,epoch
2026-12-16,08:52,142,4,1797407520
2026-12-16,09:07,138,,1797408420
```

`trend` is the sensor's trend code (the API's `TrendArrow`): `1` falling fast (`↓`), `2` falling (`↘`), `3` steady (`→`),
`4` rising (`↗`), `5` rising fast (`↑`). It is empty when unknown, e.g. for points filled in from the server history.
`epoch` is the UTC time of the measurement in seconds. The local `date` and `time` are for humans, but they are ambiguous
once a year (when the clocks go back, 02:30 happens twice) and change meaning when you travel; the epoch identifies every
reading unambiguously. Statistics, GMI, reports and the export use it to drop duplicates and to cut time windows, and fall
back to date and time only for old rows that have no epoch.

Older files are upgraded in place the first time a new reading is appended: a file from before version 1.4 (no `trend`
and no `epoch`) and one from 1.4-1.5 (no `epoch`) get the missing columns, with empty fields in the old rows. Old and
new files can sit side by side in the log folder; nothing is lost and nothing has to be converted by hand.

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

## Alerts

Config keys (see the table above): `GLUCOSE_LOW` (below = red and low alert), `GLUCOSE_HIGH` (above = orange and high
alert), `ALERT_LOW_ON`, `ALERT_HIGH_ON` (off by default), `ALERT_NODATA_MIN` (0 disables), `ALERT_HYST` (re-arm
only after the value moves this far back from the threshold), `ALERT_REPEAT_MIN` (repeat while the condition lasts).

Quiet hours (`QUIET_HOURS`, for example `12:00-13:00;23:00-06:30`) work like a snooze that comes by itself every day: all alerts are held back, except a reading
below 54 mg/dL; the menu shows *Quiet hours until HH:MM* while one is on. A wrong value is reported in the configuration warnings and ignored.

**Training mode** (*Alerts → Training → 1 hour / 2 hours*; `--training MINUTES|off` from a terminal, 1-720): for that long the low alert (and the colour of the value) is at
`TRAINING_LOW` (100 mg/dL by default) instead of `GLUCOSE_LOW`, so a fall during exercise is announced earlier; the predictive and rapid-fall alerts use it too. The dropdown says *Training
mode until HH:MM* while it lasts, and *End training mode* ends it. Afterwards everything is as before; it works with the snooze and the quiet hours, which still hold the alerts back.

For the night (`NIGHT_START`-`NIGHT_END`) the low and high limits of the alerts, the predictive and rapid-change alerts and the colour of the value can differ: `ALERT_LOW_NIGHT` and `ALERT_HIGH_NIGHT` (`0` = the day limit). Reports and statistics keep the day limits.

| Alert | Fires when | Re-arms when |
|---|---|---|
| Low | fresh reading `< GLUCOSE_LOW` | reading `>= GLUCOSE_LOW + ALERT_HYST` |
| High | fresh reading `> GLUCOSE_HIGH` | reading `<= GLUCOSE_HIGH - ALERT_HYST` |
| Falling (predictive) | the glucose is above `GLUCOSE_LOW` but on course to reach it within `ALERT_PREDICT_MIN` minutes | repeats every `ALERT_REPEAT_MIN` minutes while the fall continues |
| Rising (predictive) | `ALERT_HIGH_ON` is on, the glucose is below `GLUCOSE_HIGH` but on course to reach it within `ALERT_PREDICT_MIN` minutes | repeats every `ALERT_REPEAT_MIN` minutes while the rise continues |
| Falling fast | `ALERT_RATE_ON`, `ALERT_LOW_ON`, the value is still above `GLUCOSE_LOW`, the sensor shows a falling arrow and the fit over the last 10 minutes falls by `ALERT_RATE` or more per minute | repeats every `ALERT_REPEAT_MIN` minutes while the fall continues |
| Rising fast | `ALERT_RATE_ON`, `ALERT_HIGH_ON`, the value is still below `GLUCOSE_HIGH`, a rising arrow and a rise of `ALERT_RATE` or more per minute | repeats every `ALERT_REPEAT_MIN` minutes while the rise continues |
| High for a long time | the glucose has been above `GLUCOSE_HIGH` for `ALERT_HIGH_LONG_MIN` minutes (default 120) without a break; a gap of over 30 minutes in the readings breaks it, a reading at `GLUCOSE_HIGH - ALERT_HYST` or lower ends it; works with `ALERT_HIGH_ON` off | repeats at the longer of `ALERT_REPEAT_MIN` and 60 minutes while the glucose stays high; follows the snooze |
| Value not changing | the very same value in one new reading after another for `ALERT_STUCK_MIN` minutes (default 45; at least 20 readings); a gap of over 10 minutes between two readings starts the count again | a different value; repeats every hour while it lasts, and follows the snooze and the quiet hours |
| Falling fast after a meal | a meal note (a word of `MEAL_WORDS`) from the last 3 hours, the glucose at least `ALERT_POSTMEAL_FALL` below its highest reading of the last 30 minutes and not low yet; with earlier meals that have readings (3 at least, the last 30 days) it must also be at least 1.5 times the usual biggest 30 minute fall after them | repeats at most once an hour; off by default; follows the snooze and the quiet hours |
| Sensor ending | `ALERT_SENSOR_HOURS` or less of the sensor's wear time (`SENSOR_DAYS`) is left, or it has run out | once per sensor; follows the snooze, and a failed attempt is retried |
| No data | last known reading is `>= ALERT_NODATA_MIN` minutes old (offline, or the sensor/sharing went quiet) | a fresh reading arrives |

**Predictive low alert ("Glucose falling").** The plain low alert fires only after the threshold is crossed; this one warns
before. The plugin keeps the last ~30 minutes of fresh readings (`cache/recent`), fits a straight line through the last
10 minutes and warns when that line reaches `GLUCOSE_LOW` within `ALERT_PREDICT_MIN` minutes (default 20), e.g.
*108 mg/dL ↓: below 70 mg/dL in about 19 min*. To keep false alarms down it needs **all** of: the sensor's own trend
arrow says falling (`↓` or `↘`), at least 4 readings spanning 4+ minutes, a fall of at least 1 mg/dL per minute (the
Libre arrow boundary) and a clearly linear trend (r² ≥ 0.5). It uses the same repeat interval as the other alerts, follows the
snooze (it is not urgent: a reading below 54 mg/dL is handled by the normal low alert) and is skipped when low alerts
are off or the value is already below the threshold. `ALERT_PREDICT_MIN=0` turns it off. It extrapolates a trend; it
cannot know about food, insulin or exercise, so treat it as a heads-up, not a forecast.

**Predictive high alert ("Glucose rising").** The mirror image, e.g. *142 mg/dL ↑: above 180 mg/dL in about 19 min*: the sensor
says rising (`↗` or `↑`) and the same straight-line fit (at least 1 mg/dL per minute, r² ≥ 0.5) reaches `GLUCOSE_HIGH` within
`ALERT_PREDICT_MIN` minutes. It exists only while the high alert is on (`ALERT_HIGH_ON=1`, off by default), follows the
snooze and the repeat interval, has its own cooldown, and is skipped when the value is already above the threshold.

**Thresholds from the Libre app.** Unless `GLUCOSE_LOW` / `GLUCOSE_HIGH` are set in your config, the plugin uses the target
range you set in the Libre app. The API reports it (`targetLow` / `targetHigh`), the plugin remembers it in `cache/targets`
after the first successful fetch (until then, and when the app reports nothing usable, it uses 70 / 180) and follows
changes. Setting the two keys, or `ACCOUNT_TARGETS=0`, switches this off. Note that `config.example` has the two lines
commented out for this reason; a config copied from an older template with `GLUCOSE_LOW=70` keeps its explicit values.

**Snooze.** *Alerts → Snooze alerts* (30 min, 2 hours, until 07:00) suppresses the low, high and no-data alerts; the menu
then says until when and offers *Resume alerts*. A reading below 54 mg/dL (about 3.0 mmol/L) **still alerts** during a
snooze: it is meant for "I know, I am handling it", not for hiding an emergency. A snoozed alert is not postponed, it
is simply not evaluated, so it fires again right after the snooze ends if the condition still holds. From a terminal:
`cgm-librelinkup-swiftbar.1m.sh --snooze 45|morning|off`.

A critical-style macOS dialog with a sound appears (auto-dismissed after 10 minutes). If the dialog cannot be shown (e.g. macOS denied the permission), a regular macOS notification with the same text is used instead; if even that fails, the alert is not marked as sent, so the next refresh tries again instead of staying silent for `ALERT_REPEAT_MIN` minutes. Low and high alerts use
**fresh** readings only, never offline or stale data. The "no data" alert covers exactly that gap, so a lost
sensor or connection is not silent. State is kept in `~/.cgm-librelinkup-swiftbar/cache/alert.{low,high,nodata}`.
Texts are in `i18n/*.lang` (`T_ALERT_*`). macOS may ask once to let SwiftBar control
System Events / show notifications, so allow it.

> The alert depends on your Mac, SwiftBar and the internet. It does **not** replace the alarms of the
> FreeStyle Libre app or reader.

## Shortcuts and Apple Health

With `SHORTCUT_ON=1` (*Settings → Send readings to Shortcuts*) every new reading is written to `latest.json` in the working directory, for any program that wants to read it:

```json
{"mg_dl":112,"value":"6.2","unit":"mmol/L","trend":"stable","arrow":"→","time":"2026-12-24T09:41:00+0100","epoch":1798101660}
```

`trend` is one of `falling_fast`, `falling`, `stable`, `rising`, `rising_fast`; `mg_dl` is always in mg/dL, `value` is in your unit. With `SHORTCUT_NAME=Glucose` the Shortcut of that name is also run in the background, once per new reading, with the file as its input
(`shortcuts run Glucose --input-path latest.json`). In the Shortcuts app build it as: *Get Dictionary from Input* → *Get Dictionary Value* `mg_dl` → *Log Health Sample* (Blood Glucose, mg/dL) — or speak the value, switch a light, and so on.
Apple Health has no other door: a program cannot write to it directly, only a Shortcut can. The file holds nothing but the reading and stays on your Mac.

## Advanced

Edit in the script:

| Setting | Default | Meaning |
|---|---|---|
| `LOGIN_BACKOFF_MIN` | `10` | pause (minutes) before another sign-in attempt after the server rejected one |

## Units

`GLUCOSE_UNIT=mmol` shows mmol/L (one decimal) in the menu bar, the dropdown, alerts and statistics. Thresholds
(`GLUCOSE_LOW`, `GLUCOSE_HIGH`, `ALERT_HYST`) are then entered in mmol/L as well, e.g. `GLUCOSE_LOW=3.9`
(1 mmol/L = 18.018 mg/dL). Internally the plugin always works in mg/dL, and **the CSV logs stay in mg/dL**
(`value_mg_dl`), so switching units never changes stored data. **Thresholds left in the wrong unit are rejected**: a threshold or hysteresis outside a plausible range (20-600 mg/dL,
about 1.1-33 mmol/L; hysteresis 1-200 mg/dL) gets a configuration warning and falls back to the default, so
switching `GLUCOSE_UNIT` without updating `GLUCOSE_LOW` / `GLUCOSE_HIGH` (e.g. `70` in mmol/L mode) cannot silently
turn every reading into a "low".
