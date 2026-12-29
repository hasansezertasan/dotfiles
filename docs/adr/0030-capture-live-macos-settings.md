# Capture Live macOS Settings in the Bootstrap

## Context and Problem Statement

`bootstrap.sh` had drifted from the machine it describes. Some settings were
only ever changed by hand, the Mail section had almost no effect, and Touch ID
for `sudo` and the application firewall were not set up at all.

## Considered Options

* Add a reviewed set of settings and remove the ones that do not work
* Export whole preference domains and import them during the bootstrap
* Leave the script alone and change settings by hand

## Decision Outcome

Chosen option: "Add a reviewed set of settings and remove the ones that do not
work", because whole domains mix preferences with caches, window positions and
identifiers that should not be committed.

* Touch ID for `sudo` is enabled through `/etc/pam.d/sudo_local`. The bootstrap
  creates that file but never edits an existing one, because a broken PAM
  configuration locks `sudo` out.
* The application firewall is turned on.
* The Mail section is removed instead of requiring Full Disk Access for the
  terminal.

### Consequences

* Good, because a new machine starts closer to the current one.
* Good, because `sudo` accepts a fingerprint and the setting survives updates.
* Bad, because the firewall can prompt when an application first accepts
  incoming connections.
* Bad, because Mail preferences have to be set by hand.

## Related Research

* [Live macOS settings audit](../research/0023-live-macos-settings-audit.md)
