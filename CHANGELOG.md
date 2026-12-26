# Changelog

All notable changes to this project are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/). The version is also set in the `xbar.version` header of the script.

## [Unreleased]

## [1.38.0] - 2026-12-26 - "Willard Decker"

### Added
- **German and Spanish** (`i18n/de.lang`, `i18n/es.lang`): the whole menu, the alerts, the reports and `--doctor`, with their own words for meals, exercise and insulin (the apple, the arm and the syringe in the Notes menu) and their own weekday names. They are chosen in *Settings → Language* or found from the language of macOS. A test runs the menu, an alert, a report and `--doctor` in every language and checks that no raw key name leaks out.
- **Night hours** in *Settings → Hours and repeating* (`NIGHT_START` and `NIGHT_END`, written together by `--set NIGHT_HOURS 22-6`): until now the night limits had a list, but the hours of the night could only be changed in the file.
- **`--doctor` reports the update check**: off, or when it last asked, the newest version known, and whether a newer one exists.
- **`tools/release.sh VERSION`** makes a release in one go: checks, bumps the version, turns `[Unreleased]` into the section, builds, makes the sample report and pictures (the real menu picture stays), runs ShellCheck and every test, commits, tags, pushes and makes the GitHub release; `--no-push` stops after the tag. Tried by `tests/t_release.sh` on a copy of the working tree.
- **☕ Buy me a coffee** (*☕ Postaw kawę* in Polish): a link in *Tools*, right before *About*, to https://buycoffee.to/gdanecki; it only opens the page.
- **Check for new versions** (`UPDATE_CHECK_ON`, off by default; *Settings → Check for new versions*): once a day a plain request to the public release page of the project on GitHub (no e-mail address, no token, nothing about you) and, when a newer version exists, a line in *Tools* that opens its page; `src/057-update-check.sh`.
- **More lists in Settings**: the night low and high limits (`ALERT_LOW_NIGHT`, `ALERT_HIGH_NIGHT`), the training limit (`TRAINING_LOW`), the quiet hours (`QUIET_HOURS`: off or a usual range), the minutes between two alerts (`ALERT_REPEAT_MIN`) and the goal for the time in range (`TIR_TARGET`); each shows the current value and a click writes the new one.
- **Tests**: every text has the same `{placeholders}` in English and in Polish; the suite can be run in another time zone (`TZ=Pacific/Kiritimati tests/run.sh`; the test harness passes `TZ` on to the plugin).

### Changed
- **The menu is tidier.** Each menu holds what it is about: *Alerts* the snooze, the training mode and the check boxes of the alerts; *Reports* the reports, the CSV export and the two automatic reports; *Settings* (a menu of its own, between Reports and Tools) the general settings in ten entries, with the lists in two submenus and the language and the alert sounds; *Tools* the facts about the reading (*Info*), the log folder, the diagnostics with its state, signing in again, the link to say thanks and *About*. The setup is two dialogs; the names no longer carry a prefix, and the Polish, German and Spanish menus have no two entries with one name.
- **Settings has two submenus of lists** instead of one long list of seventeen entries: *Unit and limits* (the unit, the low and the high limit, the night limits, the training limit, the goal) and *Hours and repeating* (the night hours, the quiet hours, the minutes between two alerts); Settings holds ten entries now.
- **The setup asks for the e-mail address and the region only** (and offers the password in Terminal, as before): the unit, the language, the high alert, the goal, the quiet hours and the limits are chosen in the Settings and Alerts menus, where their current values are shown.
- **One table of the rules for `--toggle` and `--set`** (`SET_RULES`): which keys the menu may write and what a value has to be (a switch, a unit, a limit under or over the other limit, a number between two numbers, quiet hours, a language, a sound); the messages about the use are made from it.

## [1.37.0] - 2026-12-26

### Fixed
- **"Count as a meal" no longer replaces the meal words of your language**: it used to write the whole list (in the language of that moment) to `MEAL_WORDS`, so after a change of language the meal presets lost their apple. The added words go to the new `MEAL_WORDS_EXTRA` and come after the list of the language; `MEAL_WORDS` is only for a list of your own. If `MEAL_WORDS` in your config file was written by the menu, replace it with `MEAL_WORDS_EXTRA=` and the word you added.

### Changed
- **The training mode offers "1 hour"** instead of "60 min" (and "1 godzina" in Polish).
- **Export CSV** (last 30 days, all data) moved from Tools to *Reports*, after *More…*.
- **Settings is a menu of its own in the main menu**, between Reports and Tools (it was *Tools → Settings*): the same entries one level up (the chart in the menu bar, the daily summary, the Shortcuts, the unit and the limits, the language, the alert sounds, the configuration file, the setup); Tools keeps Info, the log folder, the export, the diagnostics, signing in again and About.
- **The sounds of the alerts moved** from *Alerts → Alert sounds* to *Settings → Alert sounds* (the same four lists and *Listen (without choosing)*); *Alerts* keeps the snooze, the training mode and the check boxes of the alerts.
- Polish: the toggle *Raport po zmianie sensora (automatyczny)* is told apart from the manual report of the same name, and the alerts say *Niska / Wysoka glikemia* like the rest of the menu; a test checks that no Polish text is a copy of the English one and that no two entries of the Polish menu have the same name.

### Added
- **Language** in *Settings*: Automatic (from macOS) and every installed translation by its own name (the new `T_LANG_NAME` line of a `.lang` file), the one in use checked; a click writes `LANG_CODE` (`--set LANG_CODE code|auto`, only a translation that is installed).

## [1.36.1] - 2026-12-25 - "Christopher Pike"

### Changed
- **The codename is "Christopher Pike"** (it is in the footer of the reports).

### Fixed
- In *Alerts → Alert sounds* the lists *Urgent low* and *Other alerts* were split at the space into stray entries (*Urgent*, *low:*, *Other*, *alerts:*); each is one list again.

## [1.36.0] - 2026-12-25

### Added
- **Getting started** (a short list at the top of the menu for the first days): logging is on, a first note is written, a first report was made; a step that is not done is an item that does it (*Turn on logging*, *Add your first note*, *Look at a report*); it disappears by itself when all three are done, or with *Hide this list* (`--started`).
- **Clear list** in *Notes → More… → Count as a meal*: the list of words starts afresh, and only notes written after that give words again (the notes themselves stay); the submenu stays, saying that there are no words yet.
- **A test of a bad connection over several refreshes** (`tests/t_network.sh`): the last reading stays in the title, no sign-in for a network problem, odd replies (a captive portal page, an empty body, cut-off JSON) change nothing, a long outage gives one no-data alert and the end of it clears it; the fake `curl` has two new modes, `timeout` and `flaky`.
- **A test that every entry of the menu is named in `docs/menu.md`**, so the sample cannot fall behind the menu.

### Changed
- The rows that open a submenu in the statistics, the A1C and the sensor are written with the same helpers as the rest of the menu (no hand-written dashes left); the report (`report_prepare`) and the setup (`setup_cmd`) are a function for each step. The output is the same.

## [1.35.0] - 2026-12-25

### Added
- **The report says why a part is missing**: no "After meals" section and chart without three meal notes with readings around them, no comparison table without readings in the previous period, no hardest day of the week in a period that is too short; each in a line of its own, with the numbers and the words that count (not on the one page for a visit).
- **The state beside Diagnostics** (*Tools → Diagnostics: all fine*, or *⚠️ Diagnostics: 2 to check* in orange): configuration warnings, no connection or an old reading, a rejected sign-in and a log folder that cannot be written to are counted from what the refresh already knows, without a request; a click opens the full report.
- **Today** (*Tools → Info → Today*): the same numbers as *Last 24 h*, counted from midnight, so the menu shows how the day is going.
- **Listen** (*Alerts → Alert sounds → Listen*): plays a sound without choosing it (`--play`).
- **Count as a meal** (*Notes → More… → Count as a meal*): the first words of your recent notes that are not meal words yet; one click adds the word to `MEAL_WORDS` (`--meal-word`), so "Coffee with milk" is a meal in the reports from then on.
- **Low glucose and High glucose** (`ALERT_LOW_ON`, `ALERT_HIGH_ON`) have check boxes in the Alerts menu.

### Changed
- **The menu is arranged by what things are for.** *Alerts* holds the snooze, the training mode, the check boxes of all alerts and the sounds; *Reports* ends with the two reports that are made by themselves; *Tools → Settings* keeps the general settings (the chart in the menu bar, the daily summary, the Shortcuts, the unit and the limits, the configuration file and the setup). The names no longer need a prefix ("Predicted low or high", "No data", "Weekly and monthly report"...).
- **One table for the settings** (`SETTINGS_TABLE`): a setting is one row, and the config file, the validation and the check against the documentation all come from it. The checks that depend on several settings are in `check_limits`.
- **Smaller functions**: a refresh is `main_check`, `main_fetch`, `main_patient`, `main_reading`, `main_times`, `main_log`, `main_alerts`, `main_menu`; the menu is `print_notes_menu`, `print_alerts_menu`, `print_reports_menu`, `print_tools_menu` and `print_settings_menu`, built with `menu_line`, `menu_run` and `menu_toggle` instead of hand-written dashes; `--doctor` and the analysis of a report are a function for each section; before the menu was arranged anew, the menus and the reports of nine kinds were compared byte for byte with the old ones.

### Fixed
- `ALERT_LOW_NIGHT=0`, `ALERT_HIGH_NIGHT=0` (what the setup writes for "the same as by day") were reported as invalid values.

## [1.34.0] - 2026-12-24

### Added
- **Alert sounds** (`ALERT_SOUND_LOW`, `ALERT_SOUND_HIGH`, `ALERT_SOUND_URGENT`, `ALERT_SOUND`; *Tools → Settings → Alert sounds*): a system sound or none for a low, a high, an urgent low (below 54 mg/dL, played three times) and the other alerts; choosing one plays it.
- **Choose from lists in Tools → Settings**: the unit (the limits in the config file are converted with it), the low and the high limit; `--set KEY VALUE` checks the value before it is written.
- **Daily summary** (`DAILY_SUMMARY_ON`, `DAILY_SUMMARY_HOUR`; *Tools → Settings → Daily summary*, off by default): in the evening a notification with the time in range, the lowest and the highest reading and the number of lows.
- `--doctor` checks the Shortcuts setup: the file, the `shortcuts` command and the Shortcut's name.

### Removed
- An empty `l.js` that was committed by mistake.

## [1.33.0] - 2026-12-24

### Added
- **Send readings to Shortcuts** (`SHORTCUT_ON`, `SHORTCUT_NAME`, off by default; *Tools → Settings → Send readings to Shortcuts*): every new reading is written to `latest.json` and, with a name, handed to that macOS Shortcut (`shortcuts run`), which can log it in Apple Health; see [Configuration](docs/configuration.md#shortcuts-and-apple-health).
- **Switches in Tools → Settings** for the predictive alert (`ALERT_PREDICT_ON`), the no-data alert (`ALERT_NODATA_ON`) and the weekly and monthly reports (`REPORT_AUTO`); a `0` in `ALERT_PREDICT_MIN` / `ALERT_NODATA_MIN` still means off.
- **"Falling fast after a meal" alert** (`ALERT_POSTMEAL_ON`, off by default, `ALERT_POSTMEAL_FALL`; *Tools → Settings → Alert: fall after a meal*): a meal note from the last 3 hours and a fall of 40 mg/dL or more within 30 minutes, and, once there are earlier meals with readings, faster than 1.5 times the usual biggest fall after them; it says what is usual.
- **Sensor change report** (*Reports → More… → Sensor change report*, `--sensor-report`): the first 72 hours of the current sensor next to the sensor before it, with a table and a chart by hour; with `SENSOR_REPORT_ON` (*Tools → Settings → Report after a sensor change*, off by default) it is saved to `report/archive` by itself after the 72 hours, with a notification.
- **The training mode saves a note** ("Training 60 min") when it is switched on, so the training shows in the reports.
- **The setup also asks, if you say so, for the goal for the time in range, the quiet hours, the training limit and the night limits.**

### Changed
- **The reports are brown**: a cream page with dark brown text and tan borders (and a deep brown one in dark mode), brown lines in the daily profile; green, amber and red keep their meaning. The sample reports and the pictures are made again.
- **The sample reports and the picture of the report in the README are made again** (sharp charts, the footer, the new look); the script that lights up a note is in a page once, not once per day chart.
- **The modes started with an argument return a status** instead of ending the script themselves (`generate_report`, `pdf_cmd`, `generate_export`, `note_cmd`, `setup_cmd`, ...); `dispatch_mode` ends the script. Nothing changes for the user.
- **The charts are sharp**: *Time in ranges by hour of the day* has no blur any more (the boundaries between the colours are still smooth curves, with sharp edges), and the curves of the best and the hardest day have no halo (only the line over its softly tinted area).

## [1.32.0] - 2026-12-21

### Changed
- **The picture of the menu in the README is a real screenshot** (the chart of the last 24 hours in the menu bar, the Notes submenu open); the report picture stays synthetic.
- **Training mode has its own submenu** in Alerts (*Alerts → Training → 60 min / 2 hours*, or *End training mode* while it lasts).

## [1.31.0] - 2026-12-21

### Added
- **Training mode** (*Alerts → Training mode for 60 min / 2 hours*, `--training MINUTES|off`, `TRAINING_LOW`, default 100 mg/dL): for that long the low alert and the colour of the value are at `TRAINING_LOW` instead of `GLUCOSE_LOW`, so a fall during exercise is announced earlier; the dropdown says until when, *End training mode* ends it, and the diagnostics mention it.

### Changed
- **The diagnostics (`--doctor`) speak the language of the menu**: every sentence and every heading is a text of the language files (92 new keys, English and Polish). Only the status words `OK`, `WARN`, `FAIL` and `INFO` at the start of a line stay as they are, so a report can still be searched and compared whatever the language is.
- **The pieces in `src/` follow the layers of the program** (core, data, alerts, menu, commands, report, main) instead of the order in which things were written; the functions (136 of them) and the variables after loading are exactly the same, and the nine sample reports are byte for byte the same. Everything that ran while the script was loaded now runs in one `init` function at the end.

## [1.30.0] - 2026-12-20

### Changed
- **Everything about the settings is in Tools → Settings**: *Open configuration* and *Setup…* moved there from Tools, after the two check boxes.
- **The report is built by smaller functions** (one per section, `report_prepare` and `report_html`, the largest 62 lines instead of one of 367); the pages are byte for byte the same.
- **One helper reads and writes the small state files of the cache** (`state_load`, `state_save`): the snooze, the last alert, the long high and the stuck value runs, the recent notes, the report check and the GMI time.

### Added
- **"Value not changing" alert** (`ALERT_STUCK_ON`, on by default, and `ALERT_STUCK_MIN`, 45 minutes): the very same value in one new reading after another (at least 20 readings) usually means a sensor that is stuck or has stopped measuring. It follows the snooze and the quiet hours and repeats every hour. *Tools → Settings → Alert: value not changing* switches it with a check box (■ / □); *Settings* now shows with the text style too.

## [1.29.0] - 2026-12-20 - "Robert April"

### Changed
- **The codename is "Robert April"** (it is in the footer of the reports).
- **The GMI menu is called "A1C"** (`A1C: 6.9% (14 d)`, instead of `GMI (est. A1C): …`); its last line still says it is an estimate, not a lab result, and the report keeps the name *GMI (est. A1C)*.
- **"Last 24 h" is a submenu of Info** (*Tools → Info → Last 24 h*) instead of a menu of its own in the main part of the menu.

## [1.28.0] - 2026-12-20

### Added
- **Tools → Settings**: a submenu for switches that apply at once, the first one *Chart in the main menu* with a check box (■ on, □ off) for the chart in the menu bar; it writes `MENUBAR_CHART` into the config file (`--toggle MENUBAR_CHART`) and refreshes the bar. It is shown with the image style, the only one that has a chart.
- **A little chart of the last 24 hours in front of the value in the menu bar** (the image style, `MENUBAR_CHART`, default on, needs logging): 24 hourly bars in a delicate frame, coloured by range (red, green, orange); the value takes the colour of its state, because a coloured picture cannot follow the light or dark menu bar. `MENUBAR_CHART=0` keeps the old picture.

## [1.27.0] - 2026-12-19

### Changed
- **Info is the first submenu of Tools** (time of the measurement, change, sensor) instead of a menu of its own.
- **Notes → More…**: *Add an earlier note…* and *Undo last note* are in a submenu of Notes, one level deeper.

## [1.26.0] - 2026-12-19

### Changed
- **In image mode the dropdown no longer starts with the reading as text** (`120 mg/dL →`): the picture in the menu bar already shows it.
- **The "Last 24 h" line is half as wide**: the chart in its title has one character per two hours instead of one per hour (it was the widest line of the whole menu, 386 px against about 250 px for the rest).
- **The "Last 24 h" submenu is narrower**: the low-episodes line ("Below 70: 1x, 21 min, lowest 60 mg/dL") and the goal line ("Goal 70%: ▰▰▰▰▰▰▰▰▰▰ reached") are shorter; the percentage of the goal is in the "In range" line above.
- **The menu bar picture lives in one file with a fixed name** (`cache/menubar.b64`, rewritten when the value, arrow, colour or age changes) instead of a new file in `cache/img/` for every value; the old folder is removed.
- **The Reports menu is shorter**: *Last 7 days* and *Last 14 days* stay on top, everything else (the one page for your visit, Save as PDF, this and last month, a custom range, the saved reports) is in a submenu *More…*, one level deeper.
- **Symbols in front of notes in the Notes menu**: 🍎 for a meal, 💪 for activity and 💉 for insulin (`INSULIN_WORDS`, new; `MEAL_WORDS`, `ACTIVITY_WORDS`), on the presets and the recent notes; the saved text is unchanged. The recent notes (*Again: …*) are now in a *Recent* submenu of *Notes*, which appears only when there is a note to offer and ends with *Clear recent notes* (the notes themselves stay in the file and in the reports).

### Fixed
- *Diagnostics* no longer claims "SwiftBar is not running" when `pgrep` merely could not look at the processes (a restricted environment): only "nothing found" is a warning, `ps` and `lsappinfo` get a second look first, and otherwise it says it could not tell.
- Every entry of the Notes menu that adds, undoes or clears a note now refreshes the menu at once, so a new note shows in *Recent* without waiting for the next minute.
- The header line of `notes.csv` could show up as a recent note called "note" while the file was short.

### Removed
- **The 30 minute forecast** in the dropdown (`FORECAST_MIN`), **comparing two periods** (`--compare`, *Reports → Compare two periods…*) and the **dose ticks** under the report's daily profile (`DOSE_WORDS`): the least used of the recent additions. A setting that is still in a config file is reported as an unknown one.
- **The "Last 30 days" report** (and *Save as PDF: last 30 days*) are gone from the Reports menu; the 7 and 14 day reports, a month and a custom range remain, and `--report 30` (any 1-365 days) still works from a terminal.

## [1.25.0] - 2026-12-19

### Changed
- **The source is split into pieces**: `src/NNN-name.sh` (20 files of 30-440 lines) joined by `tools/build.sh` into the one script SwiftBar loads, together with the English texts of `i18n/en.lang`. The built script is unchanged apart from a comment; it is still committed, `tools/build.sh --check` (in CI and in the tests) verifies it, and `tools/sync-en-lang.sh` is gone (the build does its job).

## [1.24.0] - 2026-12-19

### Added
- **A 30 minute forecast in the dropdown** (`FORECAST_MIN`, default 30, 0 = off): where the last ten minutes' trend leads, shown only when the trend is clear and marked as an estimate.
- **Quiet hours for the weekend** (`QUIET_HOURS_WEEKEND`): other ranges on Saturdays and Sundays.
- **Ticks for notes under the report's daily profile**: meals, activity and doses by time of day (`ACTIVITY_WORDS`, `DOSE_WORDS`, `MEAL_WORDS`).
- **The hardest day of the week** in the report's analysis (time in range by weekday, from three of each).
- **The first 24 hours of the sensors side by side** in the report, to see which sensor needed time to settle.

## [1.23.0] - 2026-12-19

### Added
- **Quiet hours** (`QUIET_HOURS`, e.g. `12:00-13:00;23:00-06:30`): the alerts stay silent like during a snooze at set times of the day (a reading below 54 mg/dL still alerts); the menu says "Quiet hours until HH:MM" while one lasts, and *Diagnostics* lists them.
- **Compare two periods** (*Reports → Compare two periods…*, `--compare PERIOD PERIOD`): any two months or ranges of dates, the earlier one as the "previous period" of the report of the later one.
- **The weekly report's notification carries the numbers**: time in range with the change from the week before, low episodes and the mean (`REPORT_AUTO`).
- **A note under "Time in ranges by hour of the day"** explaining the stacked shares, the limits and how to read the chart.
- **A footer at the end of every report** with the name, version, codename and author of the plugin and the address of the project, read from the header of the script (new `xbar.codename` line).
- **Diagnostics for the new features**: *Tools → Diagnostics* names the browser that will make the PDFs, shows the night limits (and whether they are in force now), the readings of the current sensor and leftover temporary report files.

### Fixed
- Temporary files that an interrupted report, export or PDF leaves behind (and the browser's profile folders) are removed after an hour.
- *Save as PDF* and *One page for your visit* with no log or no readings in the period now say so in a notification and make no PDF.

## [1.22.0] - 2026-12-19

### Added
- **The sensor line is a submenu with the numbers of this sensor** since its activation: readings, average, CV and the time in range, below and above (from 30 readings).
- **One page for your visit**: *Reports → One page for your visit (PDF)* (`--visit [DAYS]`) cuts the report down to the summary, the time in ranges, the consensus targets, the daily profile and the low episodes, on one A4 page.
- **Other limits at night**: `ALERT_LOW_NIGHT` and `ALERT_HIGH_NIGHT` give the alerts and the colour of the value different limits during the night (`NIGHT_START`-`NIGHT_END`); reports and statistics keep the day limits.

## [1.21.0] - 2026-12-19

### Added
- **Repeating patterns in the report's analysis**: an hour of the day at which the average was above the high (or below the low) limit on most days, a word that starts the notes shortly before most low episodes, and a word whose notes are followed by a clear rise. Non-binding, no dosing advice.
- **Your own time-in-range goal** (`TIR_TARGET`, default 70%, 0 = off): a goal line with a ten-step bar in *Last 24 h*, a progress bar in the report and a line in the analysis when your goal differs from the consensus 70%.
- **Save as PDF** (*Reports → Save as PDF: last 14 / 30 days*, `--pdf [DAYS]`): a Chromium-based browser (Chrome, Edge, Brave, Chromium or `PDF_BROWSER`) prints the report to a PDF without a window; without one the report is opened and a notification explains Cmd+P.
- **Recent notes as one-click notes**: the last distinct notes you wrote appear as *Again: …* under the presets (`NOTE_RECENT`, default 3, 0 = none).

## [1.20.0] - 2026-12-19

### Changed
- **The heat map is sharp again**: the blur is removed completely, every hour is a plain coloured cell.
- `docs/menu.md` is split: the reports and the export have their own page, `docs/reports.md`.
- Faster tests: the slowest files (`# shards: N` in the header) are split into parts that run side by side, one job per CPU (at most 8), and `CGM_TEST_TIMES=1` shows how long each part took. The whole suite takes about a minute.

### Added
- **Notes in the best and hardest day charts light up together**: hovering over a note number on the chart highlights its text under the chart, and hovering over the text highlights the number.
- **First-run setup**: *Tools → Setup…* (also on the "no e-mail" screen, and `--setup` from a terminal) asks in dialogs for the e-mail, the region, the unit, the
  language and whether to alert about high glucose; the answers are written to the config file (other lines and comments stay; nothing is written if a dialog is
  cancelled) and, when the Keychain has no password yet, Terminal opens at the `security` prompt, so the password is never in a dialog or an argument.
- **"Glucose high for a long time" alert** (`ALERT_HIGH_LONG_MIN`, default 120 minutes, 0 = off): the glucose has been above `GLUCOSE_HIGH` without a break for that long.
  It works whether or not the plain high alert is on, follows the snooze and repeats at the longer of `ALERT_REPEAT_MIN` and 60 minutes. A gap of over 30 minutes
  in the readings breaks the streak, and a reading at or below `GLUCOSE_HIGH - ALERT_HYST` ends it.

## [1.19.1] - 2026-12-19

### Fixed
- **CI: the ShellCheck job failed on the runner** (since 1.18.0) because the runner's older ShellCheck makes style notes about "variables modified in a subshell" that the
  version used here does not. CI now installs a fixed ShellCheck release (0.12.0, checked against its checksum), and those two notes are switched off in
  `.shellcheckrc` with their reason.

## [1.19.0] - 2026-12-18

### Changed
- **The best and the hardest day have a gradient too**: the curve is smooth and its colour follows the glucose (green in range, amber above, red below, blending
  around the limits, with the limits you set), over a softly tinted area; the red dots below the range are gone because the line itself turns red.
- **The curves of the best and the hardest day have a soft halo** (seven translucent strokes around the line, wide to narrow, in the colour of the glucose), so the
  colour fades out from the line like the shading of the daily profile; the curve is defined once and the halo refers to it.
- **The heat map has gradient transitions**: the cells are drawn without gaps and blurred a little (half as much as in the first version), so every hour melts into its neighbours; the tooltips
  (value and number of readings) stay on transparent cells on top.
- The means of the report are computed with more digits before they are rounded, so a mean that is almost exactly x.5 is no longer rounded twice (the independent
  check found one such case, depending on the time of day it ran).
- Tests: the alert tests no longer wait a fixed time for the background jobs that show the alert windows (which failed now and then on a busy machine) but
  until the fake programs of the sandbox have finished (`settle` in `tests/lib.sh`).

## [1.18.0] - 2026-12-18

### Fixed
- **Translation texts and meal words could inject markup into the report.** Several texts went into the charts unescaped (the hour tooltips, the labels of
  the time-in-ranges bars, the weekday names, the "not available" cells of the comparison, a meal word in the meal chart); a third-party language file is
  untrusted, so all of them are escaped now. A test puts markup into every text of a language file and checks three reports (14, 30 and 60 days).
- **The account hash of an old-format token file was recomputed on every refresh** (an extra `shasum` process). The token file is now rewritten once with the
  hash (only when the token and the user id contain nothing unsafe).
- **Every `A && B || C` of the plugin, the installer and the tools** (13 places, where `C` could also run when `B` failed) is now a plain `if`; the plugin
  is clean under ShellCheck down to the style level, and CI checks that.
- The README, CONTRIBUTING and tests/README no longer say that the test-suite has about 450 checks and takes a minute (about a thousand, two to three).

## [1.17.1] - 2026-12-18

### Fixed
- **A green filled area under one of the meal curves** in the "Change after a meal" chart (versions 1.16.0 and 1.17.0): a theme rule meant for the
  colour of green *fills* also matched green *lines* and filled them. A test now checks that no rule aimed at a line sets a fill.

### Changed
- **"Time in ranges by hour of the day" is a smooth stacked area** instead of 24 separate bars: the boundaries between the ranges are smooth curves through
  the hourly shares and a small blur softens the transitions between the colours; hovering over an hour still gives its shares.
- **The documentation shows a whole 7-day report**: `docs/images/report.png` is the full page (it used to be only the top) and the sample page and PDF in
  `docs/examples/` are the same 7-day report (`report-7d.html`, `report-7d-dark.html`, `report-7d.pdf`); the separate picture of the charts is gone because the
  whole page now shows them. All of it is made from synthetic data by `tools/make-docs-images.sh`.

## [1.17.0] - 2026-12-18

### Changed
- **Soft colour transitions in the bars** *Time in ranges* and *How fast the glucose changes*: the neighbouring colours blend into each other over a
  few per cent of the bar instead of meeting at a hard edge (the labels are unchanged; segments with no data are skipped, so the colours that meet are
  the ones really next to each other). The bars now also print in colour.
- **The daily profile is smooth.** The median line and the shading are drawn as smooth curves (monotone cubic, so they never overshoot a peak or a
  trough of the data) instead of straight segments, and the two flat bands are replaced by 18 nested translucent layers, so the colour fades smoothly
  from the median outwards (the darker, the more of the readings; the whole shading holds 5-95% of them). Hovering over an hour shows its median,
  25-75% and 5-95% and the number of readings.

## [1.16.0] - 2026-12-18

## [1.15.0] - 2026-12-18 - "Jonathan Archer"

## [1.14.0] - 2026-12-18

## [1.13.0] - 2026-12-18

## [1.12.0] - 2026-12-18

### Added
- **Dark reports.** `REPORT_THEME` = `auto` (default: the page follows the system's light/dark appearance through the browser), `light` or `dark`. Every colour
  of the page and of the charts comes from a palette per theme (the dark one has softer reds, greens and ambers), printing and the PDF stay light, and a test
  checks that every colour in the markup has a rule a theme can change. A dark sample report is in `docs/examples/`.
- **Report: nine more things.** *Against the consensus targets* (met / not met, with fixed international limits); *How fast the glucose changes* (shares of
  falling fast ... rising fast); **MAGE** and **MODD** cards; *Sensor by sensor* (readings, mean, CV, time in range, mean in the first 24 h); *Week by week*
  bars for periods of three weeks or more; *Data quality* (the longest gaps); low episodes with the fall in the 30 minutes before and your notes from the 3 hours
  before, and how many were at night; and a choice of period: **this month, last month, any month (`--report 2026-11`) or a range of dates
  (`--report 2026-12-01..2026-12-15`, also from a dialog)**, compared with the period before it.
- **Saved reports** (`REPORT_AUTO=1`, off by default): a report of the week on Sunday evening and of the month that has just ended in `report/archive/`,
  with a notification; *Reports → Open saved reports*.
- **A sample report** in `docs/examples/` (`report-14d.html` as the plugin writes it, and a PDF of it that GitHub shows), made from synthetic data by
  `tools/make-docs-images.sh`, whose demo data now has the epoch column and some notes.
- **Report: three new charts.** A **heat map** of every hour of every day (average glucose per hour; weekday × hour for periods over 31 days) with the
  **time in ranges by hour of the day** as stacked bars; the **best and the hardest day** as 24-hour charts with the notes, new sensors and the readings
  below the range marked; and the **change after a meal** (mean change from the glucose at the meal, from 30 minutes before to 3 hours after, per meal word
  and for all meals). All are SVG built in the report itself, in English and Polish, and checked against an independent Python calculation.
- **Diagnostics**: `--doctor` (and *Tools → Diagnostics*, which opens the report in a text editor) checks the tools the plugin needs, the settings and
  their warnings, the Keychain password, the folders and their permissions, the connection to the server, the session and the last failed
  request, the logs and SwiftBar itself (running, stray files and duplicate copies in its plugin folder). Lines are `OK`, `WARN`, `FAIL` or `INFO`; the
  exit status is 1 when something fails. The e-mail is masked and no secret is shown, so the report can be shared.
- **Click an error line to see the server's reply.** A reason line that comes from an exchange with the server (sign-in rejected, cannot
  reach the server, server error, rate limit, unexpected reply, an account that follows nobody) opens a window with the time, the request, the
  HTTP status and the reply, or curl's exit status in words when there was no reply, with a *Copy* button. The reply is cut and token-like
  values are masked; it is kept in `cache/lasterror` until the server answers again. `--show-error` does the same from a terminal.

### Changed
- Internal: the whole refresh (checks, fetching and signing in, the reading, the log, the alerts and the menu) is now one `main` function; the rest of
  the file only defines functions and reads the settings. The last line starts `main` only when the file is run as a script, so a test can
  `source` it and call single functions. No change in behaviour.
- Tests: a check that read the list of settings from the script had silently stopped finding it after the settings code moved into a
  function, and so checked nothing; it now fails when the list is not found.

## [1.11.0] - 2026-12-18

### Changed
- Internal: the four one-shot command line modes (`--report`, `--export`, `--snooze`, `--note`) are started from one `dispatch_mode` function
  instead of four separate checks, the first step towards a `main` function. No change in behaviour.
- Internal: reading and checking the settings, the API host, the client version, the language, the log folder and the snooze state now happen
  in named functions (`parse_config_file`, `apply_settings`, `init_api`, `init_client_version`, `find_i18n_dir`, `choose_language`, `load_texts`,
  `init_log_dir`, `load_snooze`) called in the same order as before, with their scratch variables local. No change in behaviour.

## [1.10.0] - 2026-12-18

### Added
- **Analysis and gentle suggestions** at the bottom of the report (English and Polish): observations from the report's numbers by fixed rules
  (variability, time in and out of range, the hours of the highest, lowest and least predictable glucose, nights and weekends against the rest,
  low episodes at one time of day, the rise after meals, change since the previous period), each with a general, non-binding idea for a
  steadier curve and a pointer to the care team. No dosing advice; needs 30% data coverage.
- **Rapid-change alerts** (`ALERT_RATE_ON`, `ALERT_RATE`; default on, 3 mg/dL per minute): "Glucose falling fast" (with the low alert on)
  and "Glucose rising fast" (with the high alert on), from the same least-squares line, quality checks and arrow as the predictive alerts.
- **Report**: the **GRI** (glycemia risk index, zone A-E) and the **time in a narrow range** (`NARROW_LOW` / `NARROW_HIGH`, default 80-140 mg/dL) as
  cards and in the comparison with the previous period, and a **weekdays and weekends** table next to night and day (the narrow range is a column of both).
- **`NIGHT_START` / `NIGHT_END`**: the hours of the night in the report's *Night and day* table (default 0 to 6, hours 0-23, may span midnight, e.g. 22 and 6).

## [1.9.0] - 2026-12-17

### Added
- **Earlier notes**: *Notes → Add an earlier note…* asks how many minutes ago it happened (or `--note --ago MINUTES TEXT`, up to
  24 hours), so a meal written down afterwards gets its real time.
- **Undo last note** (*Notes → Undo last note: …*, or `--note --undo`) removes the note added last. The menu entry shows the (cleaned, shortened) text.
- **After meals** in the report: when three or more notes contain a meal word (`MEAL_WORDS`, translated defaults), the average glucose at
  the meal, the highest value in the next 2 hours, the rise, the minutes to the highest and the value 2 hours after.
- *Reports → Last 30 days* (next to the 7 and 14 day reports).
- A **Reports** menu (between *Alerts* and *Info*) holding the 7, 14 and 30 day reports, moved out of *Tools*; the entries are labelled *Last N days*. The CSV export stays in *Tools*.

### Removed
- The *Tools → Refresh now* entry: SwiftBar already offers a refresh in its own menu.

## [1.8.1] - 2026-12-17

### Changed
- **The menu was restructured.** The part below the statistics is now four submenus instead of one long *Tools* list:
  - **Notes** (new): *Add a note…* and the one-click presets (*Meal*, *Insulin*, *Exercise*), moved out of *Tools*; shown while logging is on.
  - **Alerts** (new): the three snooze entries (30 min, 2 hours, until 07:00) or *Resume alerts*, moved out of *Tools*.
  - **Info** (new): the measurement time, the change and the sensor line, which used to be the first rows of the dropdown. The
    dropdown now starts with *Last 24 h* and *GMI*. The sensor row keeps its orange / red colour inside the submenu. Error screens
    without a reading have no *Info* menu.
  - **Tools**: configuration, logs, reports, export, forgetting the session, refresh and *About*.
  The order is *Notes*, *Alerts*, *Info*, *Tools*. The presets are labelled just *Meal* / *Insulin* / *Exercise* (no *Note:* prefix).
- The documentation images were regenerated for the new menu, and `tools/make-docs-images.sh` now waits for the background GMI job.
- CI: the Apple silicon test job is optional (the Intel one is required), so a missing GitHub runner no longer turns the run red.

## [1.8.0] - 2026-12-17

### Added
- **Several people on one account**: `LLU_PATIENT` (a number or part of the name) chooses whom to show; with more than one connection the
  dropdown names the person. A selection that matches nobody (or several people) shows an error instead of someone else's glucose, and the
  caches of the previous person are dropped when the person changes. Until now the first connection was always used, silently.
- **Sensor ending alert** (`ALERT_SENSOR_HOURS`, default 24, 0 = off): one alert per sensor when that many hours of wear time are left, or when it has run out.
- **One-click notes** (`NOTE_PRESETS`: Meal, Insulin, Exercise by default) save a note without a dialog.

## [1.7.0] - 2026-12-17

### Added
- **Notes**: *Tools → Add a note…* (or `--note TEXT`) saves a short note (meal, insulin, exercise, ...) to `notes.csv` in the log
  folder. The report lists the notes of its period together with the reading nearest to each and the highest and lowest reading
  of the following two hours.
- **Night and day in the report**: readings, mean, CV and time in range / below / above for 00:00-06:00 and 06:00-24:00.
- **README.pl.md** (the README in Polish), **SECURITY.md** and **CONTRIBUTING.md**.

### Changed
- CI: the test job runs on Apple silicon and Intel macOS runners (so a missing runner of one kind no longer leaves a run without a
  result) and has a timeout; ShellCheck runs on Linux; `actions/checkout` is v5.

## [1.6.1] - 2026-12-17

### Fixed
- **The sensor that was already active was never written to `events.csv`** when the plugin was upgraded from an earlier version (the
  start of a sensor was recorded only when `cache/sensor` changed). Recording is now retried on every refresh until it succeeds,
  and the cache remembers whether it did, so an upgrade and a sensor noticed while logging was off are both handled.

## [1.6.0] - 2026-12-17

### Added
- **Predictive high alert** ("Glucose rising"): the mirror image of the falling warning, e.g. *142 mg/dL ↑: above 180 mg/dL in about
  19 min*. It needs the sensor's rising arrow and the same straight-line fit, exists only while `ALERT_HIGH_ON` is on, follows the
  snooze, and shares `ALERT_PREDICT_MIN` (`0` switches both predictive alerts off).
- **Sensor changes in the report**: when the API reports a new sensor and logging is on, the plugin records it in `events.csv`
  next to the logs, and the report lists the sensors started in its period.
- **UTC epoch column in the logs** (`date,time,value_mg_dl,trend,epoch`, and in the export). Statistics, GMI, reports and the
  export identify readings and cut time windows by the epoch, so an hour that happens twice when the clocks go back is no longer
  lost as a "duplicate", and a change of time zone does not confuse the windows. Files from before (3 or 4 columns) are upgraded in
  place; rows without an epoch still work through date and time. The export has an `epoch` column (before the mmol/L one).
- **Parallel test runner**: `tests/run.sh` runs four files at a time (`-j N` / `CGM_TEST_JOBS`), about 65 seconds instead of two
  minutes; the predictive-alert tests moved to their own file `tests/t_predict.sh`. About 450 checks now.
- **ShellCheck** in CI (`-S warning`, a separate job) and `.shellcheckrc`; all scripts are clean at that level. Along the way a few unused
  variables were removed and one `echo "$(...)"` simplified (no behaviour change).
- **Screenshots** in the README and `docs/menu.md` (the dropdown and the top of the HTML report), generated from synthetic data by
  `tools/make-docs-images.sh` (needs Google Chrome; `tools/demo_logs.py` and `tools/render_menu.py` make the data and the menu picture).
- **Test-suite** (`tests/run.sh`, about 400 checks, plain bash 3.2): runs the plugin against a simulated LibreLinkUp API with
  fake `curl`, `security`, `osascript`, `open` and `defaults`, in a throw-away `HOME`. Covers the menu, configuration, sign-in,
  alerts (snooze, predictive, parallel runs), the log, statistics, reports and export (cross-checked with an independent
  Python calculation), the installer, and repository consistency (versions, translations, docs links). GitHub Actions runs it
  on every push and pull request.

### Changed
- **GMI is computed in a background job** (with a lock) instead of during a refresh. With a year of logs the hourly recomputation
  took about 1.8 s and delayed the menu bar once an hour; now the menu keeps showing the previous result, and the first run shows
  *calculating…* for a moment.

### Fixed
- The report rounded the mean and the standard deviation twice (to one decimal, then to an integer), so 32.52 was shown as 32; found
  by the independent Python check. They are now rounded once.

## [1.5.1] - 2026-12-17

### Fixed
- **A Mac without `jq`** showed the misleading "Invalid reading from the API". The plugin now checks for `jq` at start and says
  plainly that it is missing (recent macOS versions include `/usr/bin/jq`, and the README requirement now says so).
- **A missing `i18n/` folder** (e.g. the script copied without it) left the dropdown with blank labels and empty submenu
  rows. The English texts are now built into the script, so the menu is always complete; for another language the plugin
  adds a *Translations folder not found* warning.

### Added
- `tools/sync-en-lang.sh` keeps the built-in English texts in sync with `i18n/en.lang` (`--check` verifies it, for CI or a
  pre-commit hook).

## [1.5.0] - 2026-12-16

### Added
- **Predictive low alert** ("Glucose falling"): warns when a straight-line fit through the last 10 minutes reaches the low
  threshold within `ALERT_PREDICT_MIN` minutes (default 20, `0` = off), e.g. *108 mg/dL ↓: below 70 mg/dL in about 19 min*.
  Needs a falling trend arrow, at least 4 readings over 4+ minutes, a fall of at least 1 mg/dL per minute and a clearly
  linear trend; follows the snooze and the repeat interval. Uses `cache/recent` and one `awk`, and only near the threshold.

## [1.4.0] - 2026-12-16

### Added
- **Snooze alerts** from *Tools* (30 min, 2 hours, until 07:00, *Resume alerts*; `--snooze`). Low, high and no-data alerts are
  suppressed while snoozed, but a reading below 54 mg/dL always alerts. The menu says until when.
- **Thresholds from the Libre app**: `GLUCOSE_LOW` / `GLUCOSE_HIGH` default to the app's target range (`targetLow` /
  `targetHigh`, remembered in `cache/targets`) unless set in the config; `ACCOUNT_TARGETS=0` turns it off. In
  `config.example` the two lines are now commented out.
- **Report: comparison with the previous period** of the same length (mean, GMI, CV, time in / below / above range,
  low episodes), and a print stylesheet for a tidy PDF.
- **CSV export** (*Tools → Export CSV*, `--export [DAYS|all]`): sorted, de-duplicated, mg/dL (+ mmol/L column when that is
  the display unit), revealed in Finder.
- **Reports**: *Tools → Report: last 7 / 14 days* (or `script --report [DAYS]`) builds a self-contained HTML report from the
  log and opens it in the browser: summary with GMI, time in five ranges, an AGP-style daily profile (median and
  25-75% / 5-95% bands per hour of the day), a day-by-day table, low episodes and the fastest rise and fall. Computed
  locally in about 0.2 s for two weeks of data; verified against an independent calculation.
- **Last 24 h** now also shows the variability (SD and CV) and the low episodes (count, total minutes, lowest value),
  and its header says how many hours of data it is based on when that is fewer than 23.
- **Trend column** in the CSV logs (`date,time,value_mg_dl,trend`, the API's trend code 1-5, empty when unknown). Older
  files are upgraded in place the first time a reading is appended.
- The installed version is shown in the footer (*About / documentation (v1.3.0)*).

### Fixed
- **Parallel runs** (a manual refresh landing on the scheduled one) could write the same reading to the log several times
  and show the same alert twice. A reading is now claimed atomically (`cache/logged.<epoch>`) and the alert timestamp is
  updated under a short-lived lock with a re-check. Duplicate rows already in old logs are ignored by the statistics, the
  report and the export.
- Thresholds left in the wrong unit (e.g. `GLUCOSE_LOW=70` after switching to `GLUCOSE_UNIT=mmol`, which read as 70 mmol/L)
  made every reading look like a low without any warning. Thresholds outside a plausible range are now rejected with a
  configuration warning and replaced by the defaults.

## [1.3.0] - 2026-12-16

### Added
- **Sensor** line in the dropdown: `Sensor: day 11 of 14, 3 d 4 h left` from the activation time the API reports
  (`sensor.a`), with warm-up minutes, orange when less than a day is left and red when the wear time has passed;
  cached for offline use. The wear time is the `SENSOR_DAYS` setting (default 14, `0` hides the line).
- **`install.sh`**: one-command install / upgrade / `--uninstall` (copy or `--symlink`, config from the template,
  optional Keychain password, `--purge`); never touches an existing config, cache or logs when upgrading.
- **Menu bar as an image** (`MENUBAR_STYLE=image`, opt-in): the reading is drawn as a PNG (template image for normal and
  stale states, coloured for low/high) so that menu bar managers such as Bartender see an item without a changing
  title. Images are drawn with `osascript -l JavaScript` and cached in `cache/img/`; falls back to text on failure.

### Changed
- Documentation split: the README is now a short overview with a quick start; details moved to `docs/`
  (`configuration.md`, `menu.md`, `how-it-works.md`, `troubleshooting.md`).
- Code comments in the script are in English; comment alignment tidied.
- The last row of the *GMI* submenu ("Estimate, not a lab result…") now opens https://diabetes.org/about-diabetes/a1c in the
  default browser.

## [1.2.0] - 2026-12-16

### Added
- **GMI (estimated A1C)** submenu for the last 14, 30 and 90 days, computed from the log as the mean of hourly means,
  with data coverage; shown as reliable only at 70% coverage or more. Cached for an hour (`GMI_ENABLED` to disable).

## [1.1.1] - 2026-12-16

### Fixed
- Submenus (*Last 24 h*, *Configuration warnings*, *Tools*) could not be expanded: SwiftBar greys out menu items
  without an action. Parent items and informational rows now carry a harmless no-op action (`shell=/usr/bin/true`).

## [1.1.0] - 2026-12-16

### Added
- **Languages (i18n):** menu texts live in `i18n/<code>.lang`; English and Polish included. The language is detected
  from macOS (`LANG_CODE` overrides it), cached, and missing keys fall back to English.
- **Alerts** (macOS dialog + sound): low glucose, optional high glucose, and a *no data* alert when no fresh reading
  arrives for `ALERT_NODATA_MIN` minutes. Hysteresis, repeat interval and per-alert state; falls back to a system
  notification when the dialog cannot be shown.
- **CSV logging** to daily files `dd-mm-yyyy.log` (`date,time,value_mg_dl`, mode `600`), with de-duplication.
- **Log gap filling:** after a gap of `LOG_BACKFILL_MIN` minutes (Mac off, offline) the log is completed from the
  server history (`/graph`, ~12 h, 15-minute resolution).
- **Configuration file** `~/.cgm-librelinkup-swiftbar/config` (`KEY=value`, parsed, never executed) with environment
  variable overrides and `config.example`; mistakes are listed in a *Configuration warnings* submenu.
- **Single working directory** `~/.cgm-librelinkup-swiftbar/` (`config`, `cache/`, `log/`, `i18n/`), overridable with
  `CGM_HOME`.
- **Last 24 h** submenu: hourly text chart and statistics from the log (readings, min, max, average, time in range).
- **Change since the previous reading** (e.g. `+4 mg/dL in 1 min`).
- **mmol/L** display (`GLUCOSE_UNIT=mmol`); thresholds are entered in the selected unit, logs stay in mg/dL.
- **Tools** submenu: open configuration, open log folder, forget session and sign in again, refresh, documentation.
- **Reason lines** explaining why there is no fresh reading (missing Keychain password, sign-in rejected, new terms
  of use, no connection, rate limit, server error, no followed accounts).
- **Region redirect** handling (`data.redirect`) with the new region remembered, and the **client version** made
  configurable (`LLU_CLIENT_VERSION`) and raised automatically when the server requires a newer one.
- **Offline mode:** the last known reading is shown with `⚠️offline` and its age.
- Sign-in back-off (`LOGIN_BACKOFF_MIN`) after the server rejects a sign-in.
- Support for several regions via `LLU_REGION`.

### Changed
- Sign-in happens only when there is no token or the server rejected it (HTTP 401/403); network errors, 5xx and 429
  no longer trigger a sign-in.
- Reading time is shown in local time as `dd-mm-yyyy HH:MM:SS`, formatted by the plugin.
- The e-mail address moved out of the script into the configuration file.
- Fewer processes per run (about 2.5x faster): bash built-ins instead of `dirname`/`sed`/`tail`/`cat`, two `jq`
  calls, timestamp parsed in bash, language and account hash cached.
- Requests use `--connect-timeout 5` so a hung network does not freeze the menu.
- `README.md` rewritten: installation, configuration, menu, performance, troubleshooting and security notes.

### Fixed
- The no-data alert could never fire when `ALERT_NODATA_MIN` was lower than `STALE_MIN` (now raised automatically,
  with a warning).
- Parallel runs no longer overwrite each other's `last` file (PID-suffixed temporary file).
- Very large numbers in the config no longer overflow the arithmetic (limited to 5 digits).
- An alert that could not be shown no longer blocks the next attempt for `ALERT_REPEAT_MIN` minutes.
- Date parsing no longer depends on the macOS region settings.

### Security
- **Menu injection:** raw text from the API (e.g. `Timestamp`) is never printed; a `|` there could add SwiftBar
  parameters such as `shell=`. The reading time is now formatted from the parsed UTC timestamp.
- **Translation files are parsed, not executed** (no `source`), and `|` is stripped from their texts.
- The session token is no longer passed in `curl` arguments (visible in `ps`) but through curl's config input;
  tokens with unexpected characters are never used or stored.
- Values read from the API are validated as plain numbers before use in arithmetic.
- Paths given to SwiftBar `shell=` actions are restricted to a safe character set.
- Everything the plugin creates is private (`umask 077`, working directory `700`).

## [1.0.0] - 2026-12-15

### Added
- Glucose value in mg/dL with a trend arrow (`↓ ↘ → ↗ ↑`) in the menu bar, from the unofficial LibreLinkUp API.
- Colours: red below 70 mg/dL, orange above 180 mg/dL, gray when the data is stale.
- Stale-data warning with the age of the reading (default threshold 10 minutes).
- Password stored in the macOS Keychain, session token cached in `~/.cache/librelinkup` (mode `600`) and renewed
  automatically.
- SwiftBar/xbar metadata, README with installation, dependencies and disclaimers, BSD 2-Clause license.

### Security
- Fixed an injection through values returned by the API.

[Unreleased]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.38.0...HEAD
[1.38.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.37.0...v1.38.0
[1.37.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.36.1...v1.37.0
[1.36.1]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.36.0...v1.36.1
[1.36.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.35.0...v1.36.0
[1.35.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.34.0...v1.35.0
[1.34.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.33.0...v1.34.0
[1.33.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.32.0...v1.33.0
[1.32.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.31.0...v1.32.0
[1.31.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.30.0...v1.31.0
[1.30.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.29.0...v1.30.0
[1.29.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.28.0...v1.29.0
[1.28.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.27.0...v1.28.0
[1.27.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.26.0...v1.27.0
[1.26.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.25.0...v1.26.0
[1.25.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.24.0...v1.25.0
[1.24.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.23.0...v1.24.0
[1.23.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.22.0...v1.23.0
[1.22.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.21.0...v1.22.0
[1.21.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.20.0...v1.21.0
[1.20.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.19.1...v1.20.0
[1.19.1]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.19.0...v1.19.1
[1.19.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.18.0...v1.19.0
[1.18.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.17.1...v1.18.0
[1.17.1]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.17.0...v1.17.1
[1.17.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.16.0...v1.17.0
[1.16.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.15.0...v1.16.0
[1.15.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.14.0...v1.15.0
[1.14.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.13.0...v1.14.0
[1.13.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.12.0...v1.13.0
[1.12.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.11.0...v1.12.0
[1.11.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.10.0...v1.11.0
[1.10.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.9.0...v1.10.0
[1.9.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.8.1...v1.9.0
[1.8.1]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.8.0...v1.8.1
[1.8.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.7.0...v1.8.0
[1.7.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.6.1...v1.7.0
[1.6.1]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.5.1...v1.6.0
[1.5.1]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/releases/tag/v1.0.0
