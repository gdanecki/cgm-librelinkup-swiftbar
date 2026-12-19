[← Back to the README](../README.md)

# Menu

![The menu bar item and its dropdown](images/menu.png)

Contents: [Sensor](#sensor) · [Last 24 h](#last-24-h) · [GMI](#gmi-estimated-a1c) · [Tools and the footer](#tools-and-the-footer) · [Reports](#reports) · [Export](#export) · [Notes](#notes) · [Several people](#several-people-on-one-account) · [Menu bar as an image](#menu-bar-as-an-image)

```
148 →                                           <- menu bar
─────────────────────────────────────
Last 24 h  ▂▅▂···········▃                      <- submenu, hourly averages
  Readings: 1390
  Min / max: 62 / 241 mg/dL
  Average: 128 mg/dL
  In range (70–180 mg/dL): 74%
  Below: 6%   Above: 20%
  Variability: SD 36 mg/dL, CV 28%
  Below 70: 3x, 95 min in total, lowest 58 mg/dL
GMI (est. A1C): 6.9% (14 d)                     <- submenu, estimated HbA1c
  14 days: 6.9% (mean 148 mg/dL, data 92%)
  30 days: 7.0% (mean 151 mg/dL, data 88%)
  90 days: not enough data (41% coverage)
  Estimate, not a lab result. Needs 70%+ data coverage<- click: opens the ADA A1C page in the browser
─────────────────────────────────────
⚠️ Configuration warnings (2)                   <- only when the config has problems
  Config: unknown setting BOGUS (ignored)
  Config: invalid value of GLUCOSE_LOW ('abc'), using default 70
Notes                                           <- only while logging is on
  Add a note…                                   <- asks for a short text (meal, insulin, ...) and saves it to notes.csv
  Add an earlier note…                          <- asks how many minutes ago, then the text (a meal written down afterwards)
  Meal                                          <- one click saves "Meal"; also Insulin, Exercise (NOTE_PRESETS)
  Undo last note: pizza                         <- removes the note added last; only while there is one
Alerts
  Snooze alerts for 30 min                      <- also: 2 hours, until 07:00; "Resume alerts" while snoozed
Reports                                         <- only while logging is on
  Last 7 days                                   <- HTML report from the log, opens in the browser
  Last 14 days
  Last 30 days
  This month                                    <- also: Last month, Custom range… (a dialog asks for the dates), Open saved reports
Info                                            <- submenu with the facts about the reading
  Measured: 15-12-2026 13:07:05 (just now)
  Change: +4 mg/dL in 1 min                     <- vs the previous reading (1-30 min apart)
  Sensor: day 11 of 14, 3 d 4 h left            <- sensor age and time left (SENSOR_DAYS)
Tools
  Open configuration                            <- opens the config file in a text editor (creates it if missing)
  Open log folder                               <- Finder, only when logging is on and the folder exists
  Forget session and sign in again              <- removes the token and the sign-in pause (when present)
  Export CSV: last 30 days                      <- also: all data; reveals the file in Finder
  Diagnostics                                   <- a report of the installation and the connection, opened in a text editor
  About / documentation (v1.19.1)
```

**Error lines** that come from the server's reply are clickable: they open a window with the request, the HTTP status and the reply (see
[troubleshooting](troubleshooting.md)).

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

Besides the basics the submenu shows the **variability** (standard deviation and coefficient of variation, CV; a CV of
36% or less is generally considered stable) and, when there were any, the **low episodes**: how many runs of readings
below `GLUCOSE_LOW` (gaps of up to 20 minutes do not split a run), how many minutes they lasted in total and the lowest
value. When the log covers fewer than 23 of the last 24 hours the header says so (`Last 24 h (7 h of data)`), so the
numbers are not mistaken for a full day.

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
- The result is cached in `cache/gmi` and recomputed at most once an hour **in a background job** (a lock keeps it to one),
  so even a year of logs never delays a refresh: the menu keeps showing the previous result while the new one is computed.
  Right after installing, the header says *calculating…* for a moment.
  It needs logging (`LOG_ENABLED=1`) and a long enough log history; right after installing it will say "not enough
  data" for two weeks.

**This is an estimate, not a lab result.** For many people GMI differs from laboratory HbA1c by half a percentage
point or more in either direction. Do not use it for treatment decisions.

## Tools and the footer

The **Reports** entries run the plugin itself with `--report 7|14|30` and open an HTML file in your browser; see
[Reports](#reports). **About / documentation** shows the installed version.

The footer is also shown on error screens (no e-mail, no data), where the tools are most useful. Entries that work on
files (config, logs, session) appear only when the paths contain nothing but letters, digits and `._/~+@-`, because
they are passed to SwiftBar's `shell=` without quoting. Texts are in `i18n/*.lang` (`T_TOOLS`, `T_TOOL_*`, `T_CFG_*`).

## Reports

[![A complete 7 day report](images/report.png)](images/report.png)

*Reports → Last 7 / 14 / 30 days* builds a self-contained HTML page from the CSV log and opens it in the default
browser (`~/.cgm-librelinkup-swiftbar/report/report-7d.html`, mode `600`, overwritten each time). Nothing is sent
anywhere; it is computed locally in a fraction of a second. A complete sample made from synthetic data is in
[examples/report-7d.pdf](examples/report-7d.pdf) (and the page itself: [examples/report-7d.html](examples/report-7d.html)). It contains:

- **Summary**: readings, data coverage, mean, GMI (only with 70% coverage), standard deviation, CV, lowest and highest.
- **Time in ranges**: a bar with five ranges (very low `<54`, low `54`-`GLUCOSE_LOW`, in range, high up to `250`,
  very high `>250` mg/dL; shown in your unit). The neighbouring colours melt into each other over a few per cent of the bar.
- **Against the consensus targets**: the time in range, below 70 and 54, above 180 and 250 mg/dL, and the CV, each with the international target
  (Battelino et al., 2019, for adults with type 1 or 2 diabetes) and whether it is met. It uses the consensus's fixed limits, not your own range.
- **MAGE and MODD** (two more cards): the average size of the real swings (those larger than one standard deviation of the 15-minute means; a zigzag
  filter finds them) and the average difference between the same time of day on consecutive days. Smaller is steadier for both.
- **How fast the glucose changes**: the share of readings falling fast, falling, steady, rising and rising fast over the previous 15 minutes (limits 1 and
  2 mg/dL per minute, as the Libre arrows). A steadier, more linear curve has a bigger grey middle.
- **GRI** (glycemia risk index): the time very low, low, high and very high condensed into one number from 0 (best) to 100 (worst),
  with its zone A-E, using the consensus limits 54 / 70 / 180 / 250 mg/dL (not your own range), also in the comparison.
- **Time in narrow range** (80-140 mg/dL by default; `NARROW_LOW` / `NARROW_HIGH`), as a card and in the comparison.
- **Night and day**: readings, mean, CV, time in range, below and above for the night (00:00-06:00 by default; `NIGHT_START` / `NIGHT_END` change it, and it may span midnight) and the rest of the day
  (06:00-24:00), because the two usually differ a lot and a single average hides it.
- **Heat map**: every hour of every day as a coloured cell (average glucose of that hour, the cells melting into each other with a soft gradient; hover for the value and the number of readings), so a
  steady hour shows as a column of one colour and an unsteady day as a row that changes colour; for periods over 31 days it is weekday × hour instead.
  Below it, the **time in ranges by hour of the day** as a smooth stacked area (the colours melt into each other along the day; hover over an hour for its shares).
- **Weekdays and weekends**: the same table (readings, mean, CV, in range, below, above, narrow) for Monday-Friday and Saturday-Sunday,
  by local date.
- **Daily profile**: all readings of the period grouped by hour of the day, drawn as the median line over a shading that
  fades smoothly from the middle outwards (the darker, the more of the readings; the whole shaded area holds 90% of them, 5-95%), on your target
  range: an AGP-style chart that shows *when* highs and lows tend to happen. The line and the shading are smooth curves through the hourly
  values; hover over an hour for its median, 25-75% and 5-95% and the number of readings. Hours with fewer than three readings are left out.
- **Comparison with the previous period** of the same length (e.g. the 14 days before the last 14): readings, coverage, mean,
  GMI, CV, time in range / below / above, number and total minutes of low episodes, each with the change. It appears when
  the previous period has data; with less than 70% coverage there, a note says the comparison is rough.
- **Day by day** table: readings, mean, min-max, time in range and time below range.
- **Best and hardest day**: a 24-hour chart of the day with the most and the day with the least time in range (days with readings in at least 12
  hours): a smooth curve whose colour follows the glucose (green in range, amber above, red below, melting into each other around the limits) over a
  softly tinted area and a soft halo around the line that fades out from it, with your notes (numbered under the chart) and new sensors marked.
- **Low episodes** (the last 25): start, minutes, lowest value, the change in the 30 minutes before (a fall is a minus) and your notes from the three hours
  before, with how many started at night (`NIGHT_START` to `NIGHT_END`) and how many by day.
- **Sensors started in this period**, when the plugin has noticed them (see below); handy to explain a gap or a noisy first day. When two or more sensors
  had readings, a **Sensor by sensor** table gives each one's readings, mean, CV, time in and below range and its mean in the first 24 hours.
- **Week by week** (periods of three weeks or more): a stacked bar of time below, in and above the range for every week, Monday to Sunday.
- **Data quality**: the gaps of more than 30 minutes (how many, their total and share of the period) and the five longest.
- **Notes** you added (the last 100 of the period), each with the reading nearest to it (within 10 minutes) and the highest and
  lowest reading of the next two hours, so a meal or a dose can be read against what followed (see [Notes](#notes)).
- **After meals**, when at least three notes of the period contain a meal word (`MEAL_WORDS`: *meal, lunch, dinner, breakfast, supper,
  snack* by default, case ignored, outside ASCII only as far as the system locale knows case): the average glucose at the
  meal, the highest value in the next two hours, the rise to it, the minutes until it and the value two hours after. It averages your
  own notes against the readings around them, which shows how a typical meal goes; it is not advice. A chart shows the **change after a meal**: the
  mean change from the glucose at the meal every 15 minutes from 30 minutes before to 3 hours after, one line for each meal word with at least two meals and
  a thick black one for all meals (hover a line for its numbers).
- **Fastest rise and fall** over about 15 minutes.
- **Analysis and gentle suggestions** at the bottom: plain observations made by fixed rules from the numbers above, each with a general, non-binding
  idea for a steadier (more linear) curve. It covers variability (CV against the 36% consensus target), time in range, below and above range,
  the hours where the curve is highest, lowest and least predictable, nights against days, weekends against weekdays, low episodes that
  cluster at one time of day, the typical rise after meals (from your notes) and the change since the previous period. It never mentions
  medication doses, only points to your care team, and needs at least 30% data coverage. These are not medical advice.

Besides the last 7, 14 or 30 days, a report can cover **this month** (so far), **last month**, any calendar month (`--report 2026-11`) or a range of dates,
both included (`--report 2026-12-01..2026-12-15`, at most a year; *Reports → Custom range…* asks for it in a dialog). The comparison is then with the
period before it: the month before a month, or as many days as the range had. The file is named after the period, e.g. `report-2026-11.html`.

**Saved reports.** With `REPORT_AUTO=1` the plugin saves a report of the week on Sunday evening (from 18:00) and, in the first days of a month, a report
of the month that has just ended, into `report/archive/` (`report-2026-W51.html`, `report-2026-11.html`), and shows a notification. It checks once an
hour, builds the report in the background and never makes the same one twice; *Reports → Open saved reports* opens the folder. It is off by default.

**Light and dark.** With `REPORT_THEME=auto` (the default) the page follows the system's appearance: the browser asks for a dark page when macOS is in
Dark Mode, and the report switches with it; `light` or `dark` forces one of them. All the colours (the charts too) come from one palette per theme, the dark
one with softer reds, greens and ambers that stay readable on a dark background. Printing and *Save as PDF* are always light, so a handout does not
use a page of ink. A sample is in [examples/report-7d-dark.html](examples/report-7d-dark.html).

![The top of the report in dark mode](images/report-dark.png)

You can also run it from a terminal: `~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh --report 30` (1-365 days; the file
name carries the number of days). It needs logging, and it is only as good as the log: gaps in the log are gaps in
the report. The page has a print stylesheet, so *Print → Save as PDF* in the browser gives a tidy handout. Like everything
here it is an overview of CGM numbers, not medical advice. The report is meant for talking
the patterns through with your diabetes care team.

## Export

*Tools → Export CSV: last 30 days / all data* (or `--export [DAYS|all]`) writes the log as one tidy CSV to
`~/.cgm-librelinkup-swiftbar/export/glucose-30d.csv` / `glucose-all.csv` (mode `600`) and reveals it in Finder. Rows are sorted,
duplicates are dropped, values are always in mg/dL (`glucose_mg_dl`), with the trend code and the UTC `epoch`, and an extra
`glucose_mmol_l` column (after the epoch) when mmol/L is your display unit. Handy for a spreadsheet or for sharing with your doctor.

## Notes

*Notes → Add a note…* (or `--note "lunch 60 g"` from a terminal) appends a line to `notes.csv` in the log folder
(`epoch,date,time,note`); with no text on the command line a small dialog asks for it, and Cancel does nothing. It is
for what the sensor cannot know: a meal, a dose, exercise, a sick day. Commas are replaced by semicolons, control characters are
dropped and the text is cut at 200 characters, so the file stays one plain line per note. The entry appears only while logging is on.
A meal is usually written down afterwards, so *Add an earlier note…* first asks how many minutes ago it happened (1-1440; from a
terminal `--note --ago 20 "lunch"`), and the note gets that time. *Undo last note: …* (`--note --undo`) removes the note that was
added last (not the one with the latest time), one per click; the menu shows its text so you know what goes. Notes cannot be edited,
undo and add again. A note that must start with dashes can be saved with `--note -- "--text"`.

The report lists the notes of its period; the numbers beside each note are readings from the log, so they are shown
only for readings that have an epoch (everything logged since version 1.6.0). A note is not a medical record and is never sent anywhere.

One-click presets (`NOTE_PRESETS`, default *Meal;Insulin;Exercise* in your language) sit in the same *Notes* menu under the dialog entry and save their own text
without asking; give your own list separated by `;` (at most 6 entries of up to 30 characters; entries containing quotes, `|`, `=`, `\`,
`<`, `>`, `$` or a backtick are ignored because they go into a quoted menu parameter), or set it empty to hide them.

## Several people on one account

A LibreLinkUp account can follow several people. By default the plugin shows the **first** connection, and when there is more
than one the dropdown says so (`Patient: Anna K (1 of 2); set LLU_PATIENT to choose`, with the list below it). Set `LLU_PATIENT` to a
number (`2`) or to part of the name (`jan`, case ignored; first and last name together also work) to choose. If the value matches nobody,
or several people, the plugin shows an error with the list instead of falling back to another person. When the person changes,
the cached last reading, change, sensor and alert state are dropped so nothing of the previous person appears. The CSV logs are **not** separated:
to follow two people at once run two copies of the plugin (two files in the SwiftBar folder, the second one started with its own
`CGM_HOME`, see [configuration](configuration.md)) or log only one of them.

## Sensor changes

When the API reports a new sensor (a new activation time) and logging is on, the plugin adds a line to `events.csv` in the log
folder (`epoch,date,time,event`, event `sensor_start`, the time being the sensor's own activation time). Only sensors the plugin has
seen are recorded, starting with the one that is active when logging is first on (also after an upgrade). The report lists the sensors started in its period.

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
