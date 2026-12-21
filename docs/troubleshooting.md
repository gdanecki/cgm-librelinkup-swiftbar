[← Back to the README](../README.md)

# Troubleshooting

**Start with the diagnostics:** *Tools → Diagnostics* (or `~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh --doctor` in a terminal) checks the tools the plugin
needs (`jq`, `curl`, `security`, ...), the settings and their warnings, the Keychain password, the folders and their permissions, the connection to the
server (the one request a refresh makes anyway), the session and the last failed request, the logs (and when the last reading was logged) and the
SwiftBar side (is it running, are there stray files or two copies of the plugin in its plugin folder). Every line starts with `OK`, `WARN`, `FAIL` or
`INFO` (the sentences after them are in the language of the menu); from the menu the report opens in a text editor (`report/doctor.txt`), in a terminal it is printed and the exit status is 1 when something
FAILs. The e-mail address is masked and no password or token is shown, so the report can be pasted into a bug report. It is in English.

| Symptom | What to check |
|---|---|
| The dropdown shows a **red reason line** under the offline / "No data" message | It names the cause. See the table below. |
| `🩸 ?` and "No data / login error" (shown in your language, see `i18n/`) | Keychain password (`security find-generic-password -s librelinkup -a "your-address@example.com" -w`), the `LLU_EMAIL` setting, `LLU_REGION`, internet connection. A hint to set the e-mail means `LLU_EMAIL` is empty: click *Setup…* on that screen. |
| SwiftBar shows a plugin error | That the script is executable (`chmod +x`). Run it in a terminal: `~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh`. The exit code must be `0`. |
| The menu says **jq is not installed** | The plugin needs `jq` for the JSON. Recent macOS versions ship it in `/usr/bin`; otherwise `brew install jq`. |
| The menu warns **Translations folder (i18n/) not found** | Only the built-in English is available. Run `./install.sh`, or copy `i18n/` to `~/.cgm-librelinkup-swiftbar/` (not into the SwiftBar plugin folder). |
| `jq: command not found` | The script already prepends `/opt/homebrew/bin` and `/usr/local/bin` to `PATH`. If `jq` lives elsewhere, add its directory to the `export PATH=…` line near the top. |
| Constant `⚠️` with "age unknown" | The age could not be parsed. Inspect the reading: `jq '.data[0].glucoseMeasurement'` on the API response. `FactoryTimestamp` should look like `MM/DD/YYYY H:MM:SS AM/PM`. (The plugin parses it itself, in pure bash, so the macOS region settings do not matter.) |
| `⚠️` although the sensor works | Check whether the LibreLinkUp phone app also shows no fresh data. If so, the problem is the sensor or sharing, not the plugin. |
| Sign-in stopped working after a while | The API may reject an outdated client version. The plugin learns the required version from the server's reply (`data.minimumVersion`) and stores it in `cache/client_version`; you can also set `LLU_CLIENT_VERSION` (the version shown in the LibreLinkUp app). Delete `cache/client_version` to forget a learned value. The account or region may also have changed. |
| Account locked after many failures | After a rejected sign-in the plugin retries only every 10 minutes (`LOGIN_BACKOFF_MIN`). Fix the Keychain password, then `rm ~/.cgm-librelinkup-swiftbar/cache/loginfail` to retry immediately. |

**Click the reason line** when it comes from the server (sign-in rejected, cannot reach the server, a server error, too many requests, unexpected
reply, or an account that follows nobody): a window shows the time, the request (for example `api-eu.libreview.io/llu/connections`), the HTTP status
and the server's reply (or, when there was none, what curl's exit status means, e.g. "could not resolve the host name"). *Copy* puts the text on the
clipboard, handy for a bug report. The reply is cut at 1500 characters and token-like values are masked; the request itself, with the password, is
never stored. It is kept in `cache/lasterror` until the server answers normally again. Problems that are not about a reply (no password in the
Keychain, no e-mail, no `jq`) have nothing to show and are not clickable.

**Reason lines** (shown in your language, texts `T_ERR_*` in `i18n/`):

| Message | Meaning / fix |
|---|---|
| Password not found in the macOS Keychain | Add it: `security add-generic-password -s librelinkup -a "<LLU_EMAIL>" -w`. |
| Sign-in rejected by the server (HTTP …) | Wrong e-mail, password or region (or a temporary lock). The plugin pauses sign-in for `LOGIN_BACKOFF_MIN` minutes; the message shows when the next attempt is. |
| Accept the new terms of use / privacy policy | Open the LibreLinkUp app on the phone and accept them; the plugin cannot do that for you. |
| Cannot reach the LibreLinkUp server | No internet or the service is down. The last known reading is shown as `⚠️offline`. |
| Too many requests (HTTP 429) / server error (HTTP 5xx) | Temporary API problem, the plugin just keeps showing the last reading and tries again next minute. |
| The account follows nobody | Accept the invitation in the LibreLinkUp app (see [LibreLinkUp account](../README.md#librelinkup-account)). |

**Region redirect:** if the server says the account lives in another region, the plugin signs in there
automatically and remembers it in `~/.cgm-librelinkup-swiftbar/cache/region` (valid as long as `LLU_REGION` is unchanged). Delete
that file after changing accounts.

To force a fresh sign-in (e.g. after switching accounts):

```bash
rm ~/.cgm-librelinkup-swiftbar/cache/token
```

## Upgrading from older versions

Files used to live in `~/.cache/librelinkup*`, `~/.config/librelinkup.conf` and `~/.local/share/librelinkup/`:

```bash
d=~/.cgm-librelinkup-swiftbar; mkdir -m 700 -p $d/cache
mv ~/.config/librelinkup.conf $d/config 2>/dev/null
mv ~/.cache/librelinkup $d/cache/token 2>/dev/null
for n in last lang logged region loginfail; do mv ~/.cache/librelinkup-$n $d/cache/$n 2>/dev/null; done
rm -f ~/.cache/librelinkup-alert.*          # alert state is simply rebuilt
mv ~/.local/share/librelinkup/log $d/log 2>/dev/null
rm -r ~/.local/share/librelinkup; cp -r i18n $d/
```
Missing files are harmless: the plugin recreates them.

## Known limitations

- Only the first connection (`data[0]`) is used. With several followed people it shows whoever comes first.
- New terms of use / privacy policy cannot be accepted by the plugin (on purpose). The menu tells you to accept
  them once in the LibreLinkUp app.
- Without any connection **and** without a previously saved reading the menu bar shows `🩸 ?`.
