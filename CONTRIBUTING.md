# Contributing

Bug reports, ideas and pull requests are welcome. For a security problem see [SECURITY.md](SECURITY.md) instead.

## Setup

```bash
git clone git@github.com:gdanecki/cgm-librelinkup-swiftbar.git
cd cgm-librelinkup-swiftbar
./install.sh --symlink          # SwiftBar runs the script straight from your checkout
```

Needs macOS, [SwiftBar](https://github.com/swiftbar/SwiftBar), `jq`, and for the checks `python3` and `shellcheck` (`brew install shellcheck`).

## The rules of the code

- One bash script, **bash 3.2**, built from pieces: the source lives in `src/NNN-name.sh` (joined in the order of the names, nothing added),
  and `tools/build.sh` writes the single `cgm-librelinkup-swiftbar.1m.sh` that SwiftBar loads. **Edit `src/`, never the built script**, run
  `tools/build.sh`, and commit both (CI runs `tools/build.sh --check`). Adding a piece is just a new `src/NNN-name.sh` with a number between its neighbours.
  The pieces are layers, in this order: **core** (`000` header and the state helpers, `010` settings, `020`/`025` texts), **data** (`030` API, `040` log, `050` readings, `055` shortcuts, `057` the update check: the
  change, the last 24 hours, the A1C, the sensor), **alerts** (`060`), **menu** (`070` the dropdown, `075` the title and the chart in the menu bar), **commands** (`080`
  the modes started with an argument, `085` diagnostics), **report** (`090`-`130`: awk programs, charts, notes, analysis, support, the sections, the outputs) and `190`
  `main`. Nothing runs when the script is loaded except constants and the final `init` (settings, language, log folder, snooze), so a function can live in any piece;
  put it in the layer it belongs to.
  Rules for the code itself: (the `/bin/bash` of macOS): no associative arrays, no `${var,,}`, no `mapfile`. Prefer built-ins
  to new processes; the script runs every minute.
- Comments, documentation and commit messages are in English. User-visible texts are **not** hard-coded: add a key to
  `i18n/en.lang` and `i18n/pl.lang` (same keys in both), then run `tools/build.sh` because the English copy is also built
  into the script.
- Treat everything from the network, the config file and translation files as untrusted (see [SECURITY.md](SECURITY.md)).
- A new setting is one row in `SETTINGS_TABLE` (`src/010-settings.sh`: type, name, default, bounds; the name is then known to the config file and validated), and, if it is a yes/no switch of the menu, its name in `TOGGLE_KEYS` (`src/080-commands.sh`) and a `menu_toggle` line in the menu. Document it in `docs/configuration.md` and `config.example` (a test checks that every row is in both), and add a line to `CHANGELOG.md` under `[Unreleased]`.

## Checks

```bash
tests/run.sh                    # the whole suite, two to three minutes (see tests/README.md)
tests/run.sh report             # only tests/t_report.sh
shellcheck -S style cgm-librelinkup-swiftbar.1m.sh install.sh tools/*.sh      # the plugin, the installer and the tools: clean down to style notes (CI uses ShellCheck 0.12.0)
shellcheck -S warning tests/*.sh tests/fakes/*                                # the tests: warnings and errors
tools/build.sh --check
```

Add a test for every behaviour you change. Tests run the plugin as a black box in a throw-away `HOME` against fake `curl`,
`security` and `osascript`; real settings are never touched. GitHub Actions runs the same checks on every push.

## Releasing (maintainers)

Put the changes under `[Unreleased]` in `CHANGELOG.md` while you work, then run `tools/release.sh X.Y.Z` (see `--help`): it checks that
the version is newer and the tag is free, bumps `xbar.version` and `VERSION` in the header and the version in `docs/menu.md`, makes
the `[Unreleased]` section the section of the version (with `--codename "Name"` it also changes the codename) and moves the compare
links, builds the script, makes the sample report and the pictures again (the real `docs/images/menu.png` stays), runs ShellCheck and
the whole test suite, commits, tags `vX.Y.Z`, pushes with `--follow-tags` and creates the GitHub release from the changelog section.
`--no-push` stops after the tag; `--skip-tests` and `--skip-images` are for trying it out. `tests/t_meta.sh` fails when the places that hold
the version disagree.
