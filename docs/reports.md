[← Back to the README](../README.md) · [Menu](menu.md)

# Reports and export

Contents: [Reports](#reports) · [Saved reports](#saved-reports) · [Light and dark](#light-and-dark) · [Export](#export)

## Reports

[![A complete 7 day report](images/report.png)](images/report.png)

*Reports → Last 7 / 14 days* builds a self-contained HTML page from the CSV log and opens it in the default
browser (`~/.cgm-librelinkup-swiftbar/report/report-7d.html`, mode `600`, overwritten each time). Nothing is sent
anywhere; it is computed locally in a fraction of a second. A complete sample made from synthetic data is in
[examples/report-7d.pdf](examples/report-7d.pdf) (and the page itself: [examples/report-7d.html](examples/report-7d.html)). It contains:

- **Summary**: readings, data coverage, mean, GMI (only with 70% coverage), standard deviation, CV, lowest and highest.
- **Time in ranges** (with a small progress bar towards your own goal, `TIR_TARGET`, default 70%): a bar with five ranges (very low `<54`, low `54`-`GLUCOSE_LOW`, in range, high up to `250`,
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
- **Heat map**: every hour of every day as a coloured cell (average glucose of that hour, sharp cells; hover for the value and the number of readings), so a
  steady hour shows as a column of one colour and an unsteady day as a row that changes colour; for periods over 31 days it is weekday × hour instead.
  Below it, the **time in ranges by hour of the day** as a smooth stacked area (the boundaries between the colours are smooth curves along the day, with sharp edges; hover over an hour for its shares); a note under the chart explains how to read it.
- **Weekdays and weekends**: the same table (readings, mean, CV, in range, below, above, narrow) for Monday-Friday and Saturday-Sunday,
  by local date.
- **Daily profile**: all readings of the period grouped by hour of the day, drawn as the median line over a shading that
  fades smoothly from the middle outwards (the darker, the more of the readings; the whole shaded area holds 90% of them, 5-95%), on your target
  range: an AGP-style chart that shows *when* highs and lows tend to happen. The line and the shading are smooth curves through the hourly
  values; hover over an hour for its median, 25-75% and 5-95% and the number of readings. Hours with fewer than three readings are left out.
- Under the daily profile, **ticks for your notes by time of day**, one row each for meals (`MEAL_WORDS`) and activity (`ACTIVITY_WORDS`);
  hover for the text. They only show where your own notes fall in the day; nothing is concluded from them.
- **Comparison with the previous period** of the same length (e.g. the 14 days before the last 14): readings, coverage, mean,
  GMI, CV, time in range / below / above, number and total minutes of low episodes, each with the change. It appears when
  the previous period has data; with less than 70% coverage there, a note says the comparison is rough.
- **Day by day** table: readings, mean, min-max, time in range and time below range.
- **Best and hardest day**: a 24-hour chart of the day with the most and the day with the least time in range (days with readings in at least 12
  hours): a smooth curve whose colour follows the glucose (green in range, amber above, red below, melting into each other around the limits; hovering over a note number lights up its text under the chart and vice versa) over a
  softly tinted area under it (the line itself is sharp), with your notes (numbered under the chart) and new sensors marked.
- **Low episodes** (the last 25): start, minutes, lowest value, the change in the 30 minutes before (a fall is a minus) and your notes from the three hours
  before, with how many started at night (`NIGHT_START` to `NIGHT_END`) and how many by day.
- **The first 24 hours of the sensors side by side** (in the *Sensor by sensor* part, when two or more sensors started in the period): the mean glucose in half-hour
  steps from the start of each, so a sensor that needed time to settle stands out.
- **Sensors started in this period**, when the plugin has noticed them (see below); handy to explain a gap or a noisy first day. When two or more sensors
  had readings, a **Sensor by sensor** table gives each one's readings, mean, CV, time in and below range and its mean in the first 24 hours.
- **Week by week** (periods of three weeks or more): a stacked bar of time below, in and above the range for every week, Monday to Sunday.
- **Data quality**: the gaps of more than 30 minutes (how many, their total and share of the period) and the five longest.
- **Notes** you added (the last 100 of the period), each with the reading nearest to it (within 10 minutes) and the highest and
  lowest reading of the next two hours, so a meal or a dose can be read against what followed (see [Notes](menu.md#notes)).
- **After meals**, when at least three notes of the period contain a meal word (`MEAL_WORDS`: *meal, lunch, dinner, breakfast, supper,
  snack* by default, case ignored, outside ASCII only as far as the system locale knows case): the average glucose at the
  meal, the highest value in the next two hours, the rise to it, the minutes until it and the value two hours after. It averages your
  own notes against the readings around them, which shows how a typical meal goes; it is not advice. When there are fewer, the report says so in a line of its own (how many it found and which words count), so a missing section is never a mystery. A chart shows the **change after a meal**: the
  mean change from the glucose at the meal every 15 minutes from 30 minutes before to 3 hours after, one line for each meal word with at least two meals and
  a thick black one for all meals (hover a line for its numbers).
- **Fastest rise and fall** over about 15 minutes.
- **Analysis and gentle suggestions** at the bottom: plain observations made by fixed rules from the numbers above, each with a general, non-binding
  idea for a steadier (more linear) curve. It covers variability (CV against the 36% consensus target), time in range, below and above range,
  the hours where the curve is highest, lowest and least predictable, nights against days, weekends against weekdays, low episodes that
  cluster at one time of day, the **hardest day of the week** (the weekday with the lowest time in range, from three of each, when it is at least 15 points worse than the best), **repeating patterns** (an hour of the day at which the average was above the high or below the low limit on most days; a word that starts the notes shortly before most low episodes; a word whose notes are followed by a clear rise), your own goal for the time in range, the typical rise after meals (from your notes) and the change since the previous period. It never mentions
  medication doses, only points to your care team, and needs at least 30% data coverage. These are not medical advice.

Besides the last 7 or 14 days, a report can cover **this month** (so far), **last month**, any calendar month (`--report 2026-11`) or a range of dates,
both included (`--report 2026-12-01..2026-12-15`, at most a year; *Reports → More… → Custom range…* asks for it in a dialog). The comparison is then with the
period before it: the month before a month, or as many days as the range had. The file is named after the period, e.g. `report-2026-11.html`.

### Sensor change report

*Reports → More… → Sensor change report* (or `--sensor-report`) puts the first 72 hours of the current sensor next to the same hours of the sensor before it: readings,
data coverage, mean, CV, time in range, below and above, low episodes (with the change), and a chart of the mean glucose of every hour since each sensor was started. It needs the
starts of two sensors in the log (the plugin notes one when it sees a new sensor, see *Sensor changes* in [the menu](menu.md#sensor-changes)), and the current sensor must be at
least 6 hours old; when it is younger than 3 days only the hours it has are compared. The file is `report/sensor-change-<date of the start>.html`.
With `SENSOR_REPORT_ON` (*Reports → Report after a sensor change*) the report is saved to `report/archive/sensor-<date>.html` by itself, once the 72 hours of a new sensor
are over, and a notification says so. It is an overview of CGM numbers, not medical advice; a sensor that differs in the first hours may just have needed time to settle.

### One page for your visit

*Reports → More… → One page for your visit (PDF)* (or `--visit [DAYS]`, 14 days by default) makes a short version of the report and turns it into a PDF like
*Save as PDF*: only the summary, the time in ranges with your goal, the consensus targets, the daily profile (the AGP-style chart) and the low episodes,
tightened for one A4 page. It is saved as `visit-14d.html` / `.pdf` next to the full reports and does not replace them.

#### Saved reports

With `REPORT_AUTO=1` the plugin saves a report of the week on Sunday evening (from 18:00; its notification gives the time in range, the change from the week before, the low episodes and the mean) and, in the first days of a month, a report
of the month that has just ended, into `report/archive/` (`report-2026-W51.html`, `report-2026-11.html`), and shows a notification. It checks once an
hour, builds the report in the background and never makes the same one twice; *Reports → More… → Open saved reports* opens the folder. It is off by default.

### Light and dark

The reports are **brown**: the light theme is a cream page with dark brown text and tan borders, the dark theme a deep brown one with warm light text; the lines of the
daily profile are brown too. The colours that mean something stay as they are (green in range, amber above, red below, and the heat map and the bars of the rates of change).

With `REPORT_THEME=auto` (the default) the page follows the system's appearance: the browser asks for a dark page when macOS is in
Dark Mode, and the report switches with it; `light` or `dark` forces one of them. All the colours (the charts too) come from one palette per theme, the dark
one with softer reds, greens and ambers that stay readable on a dark background. Printing and *Save as PDF* are always light, so a handout does not
use a page of ink. A sample is in [examples/report-7d-dark.html](examples/report-7d-dark.html).

![The top of the report in dark mode](images/report-dark.png)

You can also run it from a terminal: `~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh --report 30` (1-365 days; the file
name carries the number of days). It needs logging, and it is only as good as the log: gaps in the log are gaps in
the report. The page has a print stylesheet, so *Print → Save as PDF* in the browser gives a tidy handout.
*Reports → More… → Save as PDF: last 14 days* (or `--pdf [DAYS]`) does it in one click: it makes the report and has a Chromium-based browser (Chrome, Edge, Brave or
Chromium from `/Applications`, or the one in `PDF_BROWSER`) print it to a PDF without opening a window, then reveals the file next to the HTML one. Without such a
browser the report is opened and a notification says to press Cmd+P; when the log has no readings for the period, a notification says so and no PDF is made. Every report ends with a footer about the plugin (name, version, codename and author, with the address of the project), taken from the header of the script.
Like everything
here it is an overview of CGM numbers, not medical advice. The report is meant for talking
the patterns through with your diabetes care team.

## Export

*Reports → Export CSV: last 30 days / all data* (or `--export [DAYS|all]`) writes the log as one tidy CSV to
`~/.cgm-librelinkup-swiftbar/export/glucose-30d.csv` / `glucose-all.csv` (mode `600`) and reveals it in Finder. Rows are sorted,
duplicates are dropped, values are always in mg/dL (`glucose_mg_dl`), with the trend code and the UTC `epoch`, and an extra
`glucose_mmol_l` column (after the epoch) when mmol/L is your display unit. Handy for a spreadsheet or for sharing with your doctor.

