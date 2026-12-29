# Live macOS settings audit

Research snapshot: 2026-12-29, macOS 27.0.1.

Every active `defaults write` in `bootstrap.sh` was compared with the live value
on this machine. Common system domains were then read for customizations the
script did not cover.

## Findings

| Area | Finding |
| --- | --- |
| Not in the script | `en_TR` locale, dark mode, no tiled window margins, Siri off, hidden input menu, battery energy mode, pointer in screenshots |
| Security | FileVault and SIP on; application firewall off; no `/etc/pam.d/sudo_local`, so no Touch ID for `sudo` |
| Typing | Automatic capitalization and the double-space period were still on, although smart quotes, dashes and autocorrect were off |
| File handlers | `.sql`, `.lua` and `.bash` opened in Devin, `.css` in Firefox Nightly, `.zsh` in Ghostty |
| Mail | Of the 13 keys the script wrote, only `PollTime` matched; 10 were unset and 2 held another value |
| Activity Monitor | `ShowCategory` was `100` with the script writing `0` |

Mail is sandboxed, so the likely cause is that the terminal had no Full Disk
Access when the script ran. This was not reproduced. That `100` means "All
Processes" is inferred from the live value, not from Apple documentation.

`/etc/pam.d/sudo` includes `sudo_local`, and the shipped
`/etc/pam.d/sudo_local.template` states that the file survives system updates.

## Left out

- Keyboard layout: input sources are nested dictionaries that are fragile to
  script.
- Dock applications: the bootstrap empties the Dock on purpose.
