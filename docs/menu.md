[← Back to the README](../README.md)

# Menu

![The menu bar item with the chart of the last 24 hours and its dropdown, the Notes submenu open](images/menu.png)

Contents: [Sensor](#sensor) · [Today and Last 24 h](#today-and-last-24-h) · [GMI](#gmi-estimated-a1c) · [Tools and the footer](#tools-and-the-footer) · [Notes](#notes) · [Several people](#several-people-on-one-account) · [Menu bar as an image](#menu-bar-as-an-image)

```
148 →                                           <- menu bar
─────────────────────────────────────
A1C: 6.9% (14 d)                                <- submenu, estimated HbA1c (the GMI)
  14 days: 6.9% (mean 148 mg/dL, data 92%)
  30 days: 7.0% (mean 151 mg/dL, data 88%)
  90 days: not enough data (41% coverage)
  Estimate, not a lab result. Needs 70%+ data coverage<- click: opens the ADA A1C page in the browser
─────────────────────────────────────
⚠️ Configuration warnings (2)                   <- only when the config has problems
  Config: unknown setting BOGUS (ignored)
  Config: invalid value of GLUCOSE_LOW ('abc'), using default 70
Getting started: 1 of 3                         <- until all three are done (or you click Hide this list): Logging is on, Add your first note, Look at a report of the last 7 days
  ✓ Logging is on                               <- the steps that are not done are items that do them: Turn on logging (notes and reports need it), Add your first note (a meal, insulin, exercise),
  □ Add your first note                            Look at a report of the last 7 days; done ones read You have written a note and You have made a report
  Hide this list
Notes                                           <- only while logging is on
  Add a note…                                   <- asks for a short text (meal, insulin, ...) and saves it to notes.csv
  🍎 Meal                                       <- one click saves "Meal"; also 💉 Insulin, 💪 Exercise (NOTE_PRESETS)
  Recent                                        <- a submenu: your last notes, one click each (NOTE_RECENT), and Clear recent notes; only once there is a note
  More…                                         <- a submenu: Add an earlier note… (asks how many minutes ago, then the text: a meal written
                                                   down afterwards), Undo last note: pizza (removes the note added last; only while there is one) and Count as a meal
                                                   (the first words of your recent notes that are not meal words yet: one click adds the word to MEAL_WORDS_EXTRA; Clear list
                                                   starts the list afresh: only notes written after that give words; the submenu stays and says No words yet: they come from your notes)
Alerts
  Snooze alerts for 30 min                      <- also: Snooze alerts for 2 hours, Snooze alerts until 07:00; "Resume alerts" while snoozed
  Training                                      <- a submenu: 1 hour, 2 hours; the low alert is at TRAINING_LOW (100 mg/dL) meanwhile; "End training mode" while it lasts
  ■ Low glucose                                 <- the alerts, each with its check box: ■ on, □ off (ALERT_LOW_ON, ALERT_HIGH_ON; off by default for the high one)
  □ High glucose
  ■ Predicted low or high                       <- the warning that the glucose is on course for a threshold within 20 minutes (ALERT_PREDICT_ON)
  ■ No data                                     <- no reading for 20 minutes (ALERT_NODATA_ON)
  ■ Value not changing                          <- a sensor that keeps showing the same value (ALERT_STUCK_ON)
  □ Fall after a meal                           <- a fast fall after a meal note (ALERT_POSTMEAL_ON, off by default)
Reports                                         <- only while logging is on
  Last 7 days                                   <- HTML report from the log, opens in the browser
  Last 14 days
  More…                                         <- a submenu of the submenu: One page for your visit (PDF), Save as PDF, This month, Last month,
                                                   Custom range… (a dialog asks for the dates), Sensor change report (the first 3 days of this sensor next to the one before it; once there are two sensors), Open saved reports
  Export CSV: last 30 days                      <- also: Export CSV: all data; reveals the file in Finder
  □ Weekly and monthly report                   <- the reports of the week and of the month, saved by themselves to report/archive: ■ on, □ off (REPORT_AUTO)
  □ Report after a sensor change                <- the report of the first 3 days of a new sensor, made by itself (SENSOR_REPORT_ON, off by default)
Settings                                        <- the general settings
  ■ Chart in the menu bar                       <- the chart in front of the value in the menu bar: ■ on, □ off (MENUBAR_CHART); only with MENUBAR_STYLE=image
  □ Daily summary                               <- in the evening one notification: time in range, lowest, highest, lows (DAILY_SUMMARY_ON, off by default)
  □ Send readings to Shortcuts                  <- every new reading to latest.json and to a macOS Shortcut (SHORTCUT_ON, off by default; Apple Health)
  □ Check for new versions                      <- once a day a plain request to GitHub for the newest release: Tools then says when there is a newer one (UPDATE_CHECK_ON, off by default)
  Language: English                             <- Automatic (from macOS) and every installed translation by its own name, the one in use checked; shown when there are two or more (LANG_CODE)
  Alert sounds                                  <- a submenu: for a low, a high, an urgent low (below 54 mg/dL, played three times) and the other alerts (Low, High, Urgent low, Other alerts) a system sound or No sound; choosing one plays it, and *Listen (without choosing)* plays any of them without choosing
  Unit and limits                               <- a submenu of lists, each with its current value in the title and the one in use checked:
    Unit: mg/dL                                 <- mg/dL or mmol/L (the limits in the config file are converted)
    Low limit: 70 mg/dL                         <- a list of usual values (GLUCOSE_LOW)
    High limit: 180 mg/dL                       <- the same for GLUCOSE_HIGH
    Night low limit: off                        <- off, or a limit for the alerts in the night hours (ALERT_LOW_NIGHT)
    Night high limit: off                       <- the same for the high alert (ALERT_HIGH_NIGHT)
    Training limit: 100 mg/dL                   <- the low alert limit while the training mode lasts (TRAINING_LOW; off = the training mode changes nothing)
    Goal for time in range: 70%                 <- your goal, shown as a bar in Today and Last 24 h and in the reports (TIR_TARGET)
  Hours and repeating                           <- a submenu of lists:
    Night hours: 00:00-06:00                    <- the hours that count as night: for the night limits and for the "Night and day" table of a report (NIGHT_START and NIGHT_END)
    Quiet hours: off                            <- off, or a range such as 22:00-07:00 in which the alerts are silent (QUIET_HOURS)
    Repeat alerts every: 15 min                 <- how long an alert waits before it comes again while the condition lasts (ALERT_REPEAT_MIN)
  Open configuration                            <- opens the config file in a text editor (creates it if missing)
  Setup…                                        <- two dialogs for the e-mail address and the region (and the password in Terminal); the first run starts here
Tools
  Info                                          <- a submenu with the facts about the reading (only with a reading)
    Measured: 15-12-2026 13:07:05 (just now)
    Change: +4 mg/dL in 1 min                   <- vs the previous reading (1-30 min apart)
    Sensor: day 11 of 14, 3 d 4 h left          <- sensor age and time left (SENSOR_DAYS), also a submenu of its own with the numbers of this sensor
    Today  ▄▅▃                                  <- a submenu of Info with the same numbers since midnight (the readings, the extremes, the time in range, the lows); it grows through the day
    Last 24 h  ▂▅▂·····▃                        <- a submenu of Info, averages of two hours each
      Readings: 1390
      Min / max: 62 / 241 mg/dL
      Average: 128 mg/dL
      In range (70–180 mg/dL): 74%
      Below: 6%   Above: 20%
      Variability: SD 36 mg/dL, CV 28%
      Below 70: 3x, 95 min, lowest 58 mg/dL
  ⬆️ Update available: v1.38.0 (this is v1.37.0)<- only with the update check on and a newer version: a click opens its page on GitHub
  Open log folder                               <- Finder, only when logging is on and the folder exists
  Forget session and sign in again              <- removes the token and the sign-in pause (when present)
  Diagnostics: all fine                         <- a report of the installation and the connection, opened in a text editor; the label says how many things need a look (⚠️ Diagnostics: 2 to check, in orange): configuration warnings, no connection or an old reading, a rejected sign-in, a log folder that cannot be written to
  ☕ Buy me a coffee                             <- a link to buycoffee.to/gdanecki (Postaw kawę in Polish): a way to say thanks, it only opens the page
  About / documentation (v1.38.0)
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

With logging on (and `STATS_ENABLED`), the line is also a small submenu with the numbers of this sensor since its activation: the date it started and
the number of readings, the average and the variability (CV), and the time in range, below and above (day limits). It appears once there are 30 readings.

## Today and Last 24 h

*Tools → Info → Today* has the same numbers as *Last 24 h*, counted from midnight (today's file of the log only), so it shows how the day is going; it appears with at least 2 readings of the day.

*Tools → Info → Last 24 h* (it used to be a menu of its own at the top).

This submenu is computed from the CSV log (today's and yesterday's file), so it needs logging (`LOG_ENABLED=1`) and
shows up once there are at least 2 readings. The chart has one character per two clock hours (their average; the line stays narrow), on a
fixed scale of 40-300 mg/dL from `▁` to `█`; `·` means no data in those two hours. The percentages are the share of readings
below, within and above `GLUCOSE_LOW`..`GLUCOSE_HIGH`. Because gap filling (`LOG_BACKFILL_MIN`) adds 15-minute points,
statistics weigh every logged reading equally rather than every minute.

Besides the basics the submenu shows the **variability** (standard deviation and coefficient of variation, CV; a CV of
36% or less is generally considered stable) and, when there were any, the **low episodes**: how many runs of readings
below `GLUCOSE_LOW` (gaps of up to 20 minutes do not split a run), how many minutes they lasted in total and the lowest
value. When the log covers fewer than 23 of the last 24 hours the header says so (`Last 24 h (7 h of data)`), so the
numbers are not mistaken for a full day.

With `TIR_TARGET` (your own goal for the time in range, default 70%) the submenu adds a goal line with a ten-step bar (`▰▰▰▰▰▰▱▱▱▱`) and
says whether the goal is reached or how many points are missing. `TIR_TARGET=0` hides it.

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

The **Reports** entries run the plugin itself with `--report` and open an HTML file in your browser; see
[Reports and export](reports.md). **About / documentation** shows the installed version.

The footer is also shown on error screens (no e-mail, no data), where the tools are most useful. Entries that work on
files (config, logs, session) appear only when the paths contain nothing but letters, digits and `._/~+@-`, because
they are passed to SwiftBar's `shell=` without quoting. Texts are in `i18n/*.lang` (`T_TOOLS`, `T_TOOL_*`, `T_CFG_*`).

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
In front of a note the menu puts a symbol for what it is about: 🍎 for a meal (the words of `MEAL_WORDS`), 💪 for activity (`ACTIVITY_WORDS`) and 💉 for insulin
(`INSULIN_WORDS`), any of them together (`🍎💉 breakfast and insulin`). They are only on the menu entry; the text that is saved is unchanged.
Below the presets there is a *Recent* submenu with your last distinct notes (`NOTE_RECENT`, default 3, 0 = none), so a note you write often is two clicks away
after the first time; the ones that are already presets, and the ones that are not safe in a menu parameter, are left out. With no recent note there is no submenu.
The last entry of *Recent*, *Clear recent notes* (`--note --clear-recent`), empties the list: only notes added after that appear in it again, and the submenu
is gone until one is. It deletes nothing: the notes stay in `notes.csv` and in the reports (the plugin just remembers how long the file was, in `cache/recent.cleared`).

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
- With logging on, a **little chart of the last 24 hours** comes before the value: 24 bars, one per hour (the mean of its readings), their height the
  glucose (40-300 mg/dL) and their colour the range it is in (dark red below 54, red below `GLUCOSE_LOW`, green in range, orange above `GLUCOSE_HIGH`, dark orange
  above 250; a grey dot where there was no reading) inside a delicate rounded frame (a thin grey outline that shows on a light and on a dark menu bar). A picture with colours cannot follow the light or dark menu bar, so the value is drawn in the colour of its
  state too (green in range, orange, red, grey when stale). `MENUBAR_CHART=0` (or *Settings → Chart in the menu bar*, a check box that writes it into the config file for you and refreshes the bar) brings back the value alone as below; without a log, or with fewer than six hours
  of readings, there is no chart either.
- Without the chart, normal and stale/offline states are **template images** (macOS tints them for light and dark menu bars; stale/offline
  is drawn lighter). Low and high readings are **coloured** red and orange (coloured images do not adapt to the menu bar).
- The picture is kept in one file with a fixed name, `cache/menubar.b64` (its key and the base64 PNG), so drawing (~0.1 s) happens only when the
  value, arrow, colour or age changes; the file is then rewritten, none is added. It can be deleted at any time.
- In image mode the dropdown does not repeat the reading as text: it starts straight with the other lines.
- If drawing fails, the plugin falls back to the normal text title.
