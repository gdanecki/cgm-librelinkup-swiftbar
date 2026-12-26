# cgm-librelinkup-swiftbar

*[Po polsku](README.pl.md)*

Tiny [SwiftBar](https://github.com/swiftbar/SwiftBar) plugin that shows your glucose level in the macOS menu bar,
using the data of a FreeStyle Libre sensor shared through LibreLinkUp.

```
112 →                                  <- menu bar: value (mg/dL or mmol/L) and trend arrow
─────────────────────────────────────
A1C: 6.9% (14 d)                       <- submenu with the estimated A1C (GMI)
Tools                                  <- submenu; its first entry Info: time of the measurement, change, sensor, Last 24 h (statistics)
```

<p align="center"><img src="docs/images/menu.png" alt="The menu bar item (a chart of the last 24 hours, the value and the trend arrow) and its dropdown with the Notes submenu open" width="720"></p>

> **Disclaimer:** this project uses the unofficial LibreLinkUp API and is not affiliated with Abbott.
> It is **not a medical device** and must not replace the official FreeStyle Libre app or reader
> for treatment decisions. The API may change without notice.

## Features

- Glucose value in **mg/dL or mmol/L** with a trend arrow (`↓ ↘ → ↗ ↑`), colours for low and high values, and the
  change since the previous reading.
- **Alerts** (system dialog + sound): low glucose, a **predictive "glucose falling" warning** before the threshold is
  reached (and "rising" before the high one), optional high glucose, and "no data" when readings stop arriving.
- **Sensor** line: age of the current sensor and time left, with a one-time alert before it ends.
- **Last 24 h** submenu: hourly chart, min / max / average, time in range, variability (SD, CV) and low episodes.
- **HTML reports** (7 or 14 days, a month, or any range of dates; optionally saved weekly and monthly): time in ranges, an AGP-style daily profile, a comparison with the previous period and a
  day-by-day table; **CSV export** of the log.
- **Several people**: an account that follows more than one person can choose whom to show (`LLU_PATIENT`).
- **Diagnostics** (`--doctor`, or *Tools → Diagnostics*): checks the tools, settings, Keychain, connection, logs and SwiftBar, and prints a report that is safe to share.
- **Notes** (meal, insulin, exercise) from the menu, with one-click presets; the report shows them with the glucose around them, plus a night / day split.
- **Snooze** for alerts from the menu (a reading below 54 mg/dL still alerts); thresholds follow the **target range from
  the Libre app** unless you set your own.
- **GMI (estimated A1C)** submenu for the last 14, 30 and 90 days.
- **CSV logs** of every reading, with automatic filling of gaps from the server history.
- **Offline mode** (last known reading marked `⚠️offline`), stale-data warning, and a clear reason line when something
  is wrong (wrong password, new terms of use, no network, ...).
- English, Polish, German and Spanish interface, auto-detected (or chosen in *Settings → Language*); adding a language is one file.
- Optional **image mode** for the menu bar, useful with Bartender-like menu bar managers.
- Password in the macOS **Keychain**; secrets never appear in process arguments (`ps`); untrusted API data is validated.

## What it looks like

The picture above is a real screenshot of the menu bar item (the chart of the last 24 hours, the value and the trend arrow) and its dropdown with the *Notes* submenu
open; below is a complete 7-day HTML report, the whole page, as you get it from *Reports → Last 7 days* (click the picture for the full size). The report is made from
**synthetic** data, not from a real person.

<p align="center"><a href="docs/images/report.png"><img src="docs/images/report.png" alt="A complete 7 day HTML report: summary, targets, time in ranges, heat map, best and hardest day, low episodes, notes, meals, data quality and the analysis" width="640"></a></p>

The same report as a PDF, which GitHub shows in the browser: [docs/examples/report-7d.pdf](docs/examples/report-7d.pdf); the page itself, as the plugin writes it, is [docs/examples/report-7d.html](docs/examples/report-7d.html) (download it and open it in a browser to see the tooltips and the dark mode).

## Requirements

| Component | Purpose | Install |
|---|---|---|
| macOS | Keychain (`security`), `shasum`, BSD `date` | |
| [SwiftBar](https://github.com/swiftbar/SwiftBar) | runs the plugin | `brew install --cask swiftbar` |
| `jq` | JSON parsing | built into recent macOS (`/usr/bin/jq`); otherwise `brew install jq` |
| `curl` | HTTP requests | built into macOS |
| LibreLinkUp account | data source | see below |

### LibreLinkUp account

The plugin signs in as a **follower** in LibreLinkUp, not as the sensor owner:

1. In the FreeStyle Libre app (the account of the person wearing the sensor) open the sharing settings
   (*Connected Apps → LibreLinkUp*) and invite the follower's e-mail address.
2. Install the **LibreLinkUp** app on a phone, create an account with that e-mail and accept the invitation.
3. Make sure the LibreLinkUp app shows live readings. The plugin only works once it does.

## Quick start

```bash
brew install --cask swiftbar                                 # once; also `brew install jq` if `jq --version` fails
git clone git@github.com:gdanecki/cgm-librelinkup-swiftbar.git
cd cgm-librelinkup-swiftbar
./install.sh                                                 # asks for the e-mail and the password
```

Then start SwiftBar (pick a plugin folder on first launch) and choose *Refresh All*; *Settings → Setup…* asks for the e-mail address and the region in two dialogs (the rest is chosen in the Settings and Alerts menus). `install.sh` copies the plugin
into SwiftBar's plugin folder, puts the translations and a config file in `~/.cgm-librelinkup-swiftbar/`, and offers to
store the password in the Keychain. Useful options: `--symlink` (link instead of copy, handy for development),
`--email`, `--plugin-dir`, `--no-password`, `--yes`; `./install.sh --uninstall` removes it again
(`--help` lists everything). Re-running it upgrades the plugin and keeps your config.

<details>
<summary>Manual installation</summary>

```bash
cp cgm-librelinkup-swiftbar.1m.sh ~/SwiftBar/ && chmod +x ~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh
mkdir -m 700 -p ~/.cgm-librelinkup-swiftbar && cp -r i18n ~/.cgm-librelinkup-swiftbar/    # NOT into the plugin folder
cp config.example ~/.cgm-librelinkup-swiftbar/config && open -e ~/.cgm-librelinkup-swiftbar/config   # set LLU_EMAIL
security add-generic-password -s librelinkup -a "your-address@example.com" -w            # prompts for the password
```

The `.1m.` in the file name sets the refresh interval to one minute; there is little point polling more often.
</details>

The minimum configuration is your e-mail (`LLU_EMAIL`) and the password in the Keychain. Everything else has a
default; see [Configuration](docs/configuration.md).

## Documentation

| Document | Contents |
|---|---|
| [docs/configuration.md](docs/configuration.md) | working directory, every setting, Keychain, region, language, units, logging, alerts |
| [docs/menu.md](docs/menu.md) | what the menu shows: sensor, last 24 h, GMI, tools, notes, several people, menu bar as an image |
| [docs/reports.md](docs/reports.md) | the HTML reports (every section, periods, saved reports, light and dark) and the CSV export |
| [docs/how-it-works.md](docs/how-it-works.md) | request flow, performance, security notes |
| [docs/troubleshooting.md](docs/troubleshooting.md) | symptoms and fixes, reason lines, upgrading, known limitations |
| [CHANGELOG.md](CHANGELOG.md) | what changed in each version |
| [README.pl.md](README.pl.md) | this page in Polish |
| [CONTRIBUTING.md](CONTRIBUTING.md) | how to build, test and change the plugin |
| [SECURITY.md](SECURITY.md) | how to report a vulnerability, what the plugin protects |

## Development

`tests/run.sh` runs the whole test-suite (about a thousand checks, two to three minutes; plain bash, nothing is installed and your real
settings are never touched). It runs the plugin as a black box against a simulated LibreLinkUp API and cross-checks the report
and statistics with an independent Python calculation. See [tests/README.md](tests/README.md). GitHub Actions runs it on every
push. The script is built from the pieces in `src/` and `i18n/en.lang`: edit those, then run `tools/build.sh` and commit the built script with them (see `CONTRIBUTING.md`).

## License

BSD 2-Clause, see [LICENSE](LICENSE).
