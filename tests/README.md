# Tests

A black-box test-suite for the plugin, written in plain bash (no frameworks), run with the bash that ships with macOS (3.2),
exactly like SwiftBar runs the plugin.

```bash
tests/run.sh                      # everything, one job per CPU (at most 8); slow files run in parts (about a minute)
tests/run.sh -j 1                 # one file at a time (several times longer; or CGM_TEST_JOBS=N)
tests/run.sh alerts login         # only tests/t_alerts.sh and tests/t_login.sh
# (tests/t_release.sh tries tools/release.sh on a throw-away copy of the working tree: no push, no Chrome, no tests inside)
CGM_TEST_ONLY=snooze tests/run.sh alerts     # only tests whose name contains "snooze"
CGM_PLUGIN=/path/to/other.sh tests/run.sh    # test another copy of the script (handy for mutation checks)
TZ=Pacific/Kiritimati tests/run.sh            # the whole run in another time zone (the plugin gets the same TZ): finds tests that depend on the time of day
```

Exit status 0 means everything passed; `skip` lines (no `python3`, no AppKit for the image tests) are not failures.

## How it works

- **Sandbox per test.** `lib.sh` creates a throw-away `HOME` with a cached token and the translations, runs the plugin with a
  clean environment (`env -i`, nothing leaks in from your shell) and deletes everything afterwards. Your real
  `~/.cgm-librelinkup-swiftbar`, Keychain and SwiftBar are never touched.
- **Fake programs** in `tests/fakes/` shadow `curl` (an API simulator driven by `FK_*` variables, see the comment at the top
  of `fakes/curl`), `security`, `osascript` (records alert windows and notifications), `afplay`, `open` and `defaults`.
  Requests are logged to `$SB/curl.log`, so tests can assert what was sent (and that the token is not in the arguments).
- **A patched copy of the plugin** is used, with two lines changed: the `PATH` export is dropped (so the fakes stay first) and
  `NOW` honours `NOW_FIX`, which lets a test move the clock (the predictive alert and snooze tests simulate hours minute by minute).
- **Independent oracles.** The report and the export are checked against numbers recomputed in Python from the same CSV
  files (`tests/oracle/`), so the plugin's `awk` is not compared with itself.
- **Sourcing.** The plugin defines everything and starts `main` only when it is run as a script, so `t_meta.sh` can `source` it and call single
  functions (`fmt_into`, `tr_`, `ver_gt`, `is_meal_note`, ...), which is handy for pure logic that is awkward to reach through the menu.
- **Repository checks** (`t_meta.sh`): syntax under bash 3.2, version numbers (script header, `VERSION`, CHANGELOG), `en.lang` and
  `pl.lang` having the same keys, every used key being defined and every defined key used, the built-in English copy being up
  to date, documentation links, every setting being documented, no personal data, and the timestamp parser against `date`.

## Files

| File | Covers |
|---|---|
| `t_basic.sh` | menu bar line, colours, stale / offline / error screens, languages, units, injection through API text, missing `jq` / `i18n` |
| `t_config.sh` | config file, environment overrides, validation and warnings, thresholds from the Libre app, the first-run setup (`--setup`) |
| `t_login.sh` | token renewal, back-off, region redirect, client version, secrets kept out of arguments |
| `t_alerts.sh` | low / high / no-data alerts, cooldown, hysteresis, fallbacks, snooze, parallel runs |
| `t_predict.sh` | the predictive alerts (falling before the low threshold, rising before the high one) with simulated minute-by-minute readings |
| `t_log.sh` | CSV rows, the trend and epoch columns, upgrading old files, de-duplication, gap filling, sensor-change events |
| `t_stats.sh` | "Last 24 h" and GMI against independently computed numbers |
| `t_menu.sh` | the sensor line, the image mode, safety of menu actions |
| `t_report.sh` | the HTML report and the CSV export |
| `t_doctor.sh` | `--doctor`: a healthy installation and one broken thing at a time |
| `t_install.sh` | `install.sh`: install, upgrade, symlink mode, uninstall and its safety checks |
| `t_meta.sh` | repository consistency (see above) |

## Lint

The plugin, `install.sh` and `tools/` are kept clean under [ShellCheck](https://www.shellcheck.net/) down to the *style* level (a few checks that
do not apply are switched off in `.shellcheckrc`, each with its reason), the tests at warning level. CI installs ShellCheck and fails on anything it
reports:

```bash
shellcheck -S style cgm-librelinkup-swiftbar.1m.sh install.sh tools/*.sh
shellcheck -S warning tests/*.sh tests/fakes/*
```

Style-level notes are intentionally not enforced (for example `A && B || C` used as a cheap `if`, or single-quoted `awk`
programs). The one file-wide exception, SC2154 in the plugin, is explained at the top of the script: many variables are set
through `printf -v` and indirect expansion, which ShellCheck cannot follow.

## Adding a test

Add a function named `test_something` to the matching file; it runs in its own sandbox. Use `plug VAR=VALUE ...` to run the plugin
(`plug -- --report 7` passes arguments), `assert_eq / assert_contains / assert_match / assert_file` and friends, and the
`FK_*` knobs to shape the API's answers. When the sources in `src/` or the English texts change, run `tools/build.sh` (the tests run the built script).
