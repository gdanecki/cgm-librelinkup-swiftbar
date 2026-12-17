# Security

## Reporting a vulnerability

Please do **not** open a public issue for a security problem. Use GitHub's private reporting instead:
**Security → Report a vulnerability** on <https://github.com/gdanecki/cgm-librelinkup-swiftbar>. Describe what you found,
how to reproduce it and which version you used (*Tools → About* shows it). This is a hobby project, so there is no formal
response time, but a report will be read and answered.

Only the latest release is maintained.

## What the plugin tries to protect

- **The password** lives in the macOS Keychain. It is handed to `jq` through an environment variable and to `curl` through
  stdin, so it never appears in a process list.
- **The session token** is passed to `curl` through its config input (`-K`), not in the arguments, and is stored with mode `600`.
- **Untrusted data** (the API reply, the config file, translation files) is validated before use. Config and language files are
  parsed, never sourced, so they cannot run code. Texts that reach the SwiftBar menu cannot inject menu parameters (`|`, `shell=`).
- **Files** the plugin creates are private (`umask 077`). Paths given to SwiftBar's `shell=` are checked against a strict whitelist
  of characters.
- **Nothing is sent anywhere** except the requests to the LibreLinkUp servers. Reports, exports and notes stay on your disk.

More detail is in [docs/how-it-works.md](docs/how-it-works.md#security-notes).

## Out of scope

- The LibreLinkUp API is unofficial and can change or be withdrawn by Abbott.
- Anyone who can read your home directory or your unlocked Keychain can read your data; the plugin cannot defend against that.
- The plugin is **not a medical device** and must not be used for treatment decisions.
