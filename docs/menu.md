[← Back to the README](../README.md)

# Menu

Contents: [Sensor](#sensor) · [Last 24 h](#last-24-h) · [GMI](#gmi-estimated-a1c) · [Tools and the footer](#tools-and-the-footer) · [Menu bar as an image](#menu-bar-as-an-image)

```
148 →                                           <- menu bar
─────────────────────────────────────
Measured: 15-12-2026 13:07:05 (just now)
Change: +4 mg/dL in 1 min                       <- vs the previous reading (1-30 min apart)
Sensor: day 11 of 14, 3 d 4 h left              <- sensor age and time left (SENSOR_DAYS)
Last 24 h  ▂▅▂···········▃                      <- submenu, hourly averages
  Readings: 1390
  Min / max: 62 / 241 mg/dL
  Average: 128 mg/dL
  In range (70–180 mg/dL): 74%
  Below: 6%   Above: 20%
GMI (est. A1C): 6.9% (14 d)                     <- submenu, estimated HbA1c
  14 days: 6.9% (mean 148 mg/dL, data 92%)
  30 days: 7.0% (mean 151 mg/dL, data 88%)
  90 days: not enough data (41% coverage)
  Estimate, not a lab result. Needs 70%+ data coverage<- click: opens the ADA A1C page in the browser
─────────────────────────────────────
⚠️ Configuration warnings (2)                   <- only when the config has problems
  Config: unknown setting BOGUS (ignored)
  Config: invalid value of GLUCOSE_LOW ('abc'), using default 70
Tools
  Open configuration                            <- opens the config file in a text editor (creates it if missing)
  Open log folder                               <- Finder, only when logging is on and the folder exists
  Forget session and sign in again              <- removes the token and the sign-in pause (when present)
  Refresh now
  About / documentation
```

**Change** compares the reading with the previous *different* one (kept in `cache/delta`), shown when they are 1-30
minutes apart; the offline view keeps the last known change.

## Sensor

The API reports when the current sensor was activated (and how long its warm-up lasts), so the dropdown shows
`Sensor: day 11 of 14, 3 d 4 h left`. The API does **not** report the wear time, so it comes from the `SENSOR_DAYS`
setting (default 14; use 15 for a Libre 3 Plus, `0` hides the line). The line turns **orange** when less than a day is left
and **red** once the nominal wear time has passed; while the sensor warms up it shows the minutes left. The activation
time is cached in `cache/sensor`, so the line is also shown while offline.

## Last 24 h

This submenu is computed from the CSV log (today's and yesterday's file), so it needs logging (`LOG_ENABLED=1`) and
shows up once there are at least 2 readings. The chart has one character per clock hour (average of that hour), on a
fixed scale of 40-300 mg/dL from `▁` to `█`; `·` means no data in that hour. The percentages are the share of readings
below, within and above `GLUCOSE_LOW`..`GLUCOSE_HIGH`. Because gap filling (`LOG_BACKFILL_MIN`) adds 15-minute points,
statistics weigh every logged reading equally rather than every minute.

## GMI (estimated A1C)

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

## Tools and the footer

The footer is also shown on error screens (no e-mail, no data), where the tools are most useful. Entries that work on
files (config, logs, session) appear only when the paths contain nothing but letters, digits and `._/~+@-`, because
they are passed to SwiftBar's `shell=` without quoting. Texts are in `i18n/*.lang` (`T_TOOLS`, `T_TOOL_*`, `T_CFG_*`).

## Menu bar as an image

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
