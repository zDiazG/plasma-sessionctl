# Command reference

This guide describes the `plasmactl` command grammar. For installation and
host integration, see [INSTALLATION.md](INSTALLATION.md). Run `plasmactl --help`
or `plasmactl start --help` for a compact index.

## Lifecycle commands

The lifecycle backend is selected by `PLASMA_SESSION_BACKEND` or
`--session-backend=legacy|systemd-scope`. The managed display-set commands
require `systemd-scope`.

```text
plasmactl start [--profile NAME|ID] [--add-display N[,N...]] [--remove-display N[,N...]] [--gpu igpu|dgpu|auto]
plasmactl restart [the same options]
plasmactl stop [--profile NAME|ID | main | display N]
plasmactl autostart [--profile NAME|ID]
```

With no profile selector, `start` and `restart` use the last display set that
completed successfully. Before any set has been recorded, they use the normal
base start behavior. A successful start records the profile ID, not its title.
Failed starts do not change the last-used ID. `SUNSHINE_PROFILE` is a separate
setting: `normal`, `safe` and `performance` select encoder configuration and
are not display-set names.

Profile names and IDs are case-sensitive. Either may be used wherever `NAME`
or `ID` appears. A selector that matches more than one profile by ID/title is
rejected as ambiguous. The profile file is
`~/.config/plasmactl/display-sets.json`; each entry has an `id`, a customizable
`title`, a non-empty `displays` array, optional `plasma_gpu` for the KWin
compositor, `gpu` for Sunshine streams, and per-display `gpus` stream roles.
Display identifiers are `main` and slots `1` through `4`.

## Equivalent selector forms

The following forms resolve to the same lifecycle actions:

```bash
plasmactl start --profile desk
plasmactl --profile desk start
plasmactl profile desk start
plasmactl desk start
plasmactl restart desk

plasmactl main
plasmactl main start
plasmactl start main
plasmactl main restart
plasmactl stop main

plasmactl display 1
plasmactl display 1 start
plasmactl start display 1
plasmactl display 1 restart
plasmactl stop display 1
```

`main` and `display N` target only that stream. `profile NAME` targets the
stored set. A bare `stop` stops the complete managed execution; `stop main`,
`stop display N` and `stop profile NAME` stop only the selected stream(s).
Targeted stop requires a valid managed execution record and stops only the
selected Sunshine stream or streams. Plasma remains running.

## Per-activation display changes

Add/remove clauses change the selected set for that one start or restart. They
do not rewrite the stored profile:

```bash
plasmactl restart --profile desk --remove-display 2
plasmactl start --profile desk --add-display 3,4
plasmactl start --profile desk --remove-display 2 --add-display 3:dgpu 4:igpu
plasmactl start --add-display 1 2 3
plasmactl start display add 1, 2, 3
```

Options and clauses may appear before or after the lifecycle verb/selector.
Display numbers may be comma-separated or separate arguments. `N:igpu`,
`N:dgpu` and `N:auto` set a role for a display being added. An already selected
display is not duplicated by `add`. `remove` accepts only display numbers and
cannot carry GPU roles. A result with no streams is rejected. Omitting a role
uses the profile's per-display role, then its set-wide role, then normal
controller defaults.

Use `--gpu` to set the one-shot role for the activation's default resolution:

```bash
plasmactl start --profile desk --gpu dgpu
plasmactl start --gpu=igpu --add-display 3
plasmactl profile desk gpu dgpu       # Default Sunshine stream role
plasmactl profile desk graphics dgpu  # KWin compositor role
```

The `profile NAME gpu ROLE` command updates the saved Sunshine stream role;
`profile NAME graphics ROLE` updates the saved KWin compositor role. The
`plasma_gpu` property does not override explicit `--gpu` or the host's GPU
default when set to `auto`. For a temporary change to an extra output, use
`plasmactl display gpu N ROLE --temporary`; the
temporary flag is also accepted by `display default ROLE --temporary`. Without
`--temporary`, `display gpu` persists the output role.

## Extra-output management

These commands manage virtual outputs after a scope-backed Plasma session has
started. They are distinct from the per-activation `--add-display` and
`--remove-display` clauses:

```bash
plasmactl display add [N] [WIDTHxHEIGHT]
plasmactl display remove N|all
plasmactl display list
plasmactl display gpu N igpu|dgpu|toggle [--temporary]
plasmactl display default [igpu|dgpu] [--temporary]
plasmactl display firewall [N]
```

`display add` without an explicit slot chooses an available slot. Slots are
limited to `1`–`4`. `display default` reconciles the configured default slot
set; it is not a named display-set profile. `--temporary` is valid only for
`display gpu` and `display default`.

## GPU and other global options

`--gpu=igpu`, `--gpu=dgpu`, `--gpu=auto`, `--igpu` and `--dgpu` apply to one
activation. For Sunshine streams, per-display `gpus` values take precedence;
the explicit one-shot `--gpu` role overrides the set-wide `gpu` value, then
configured display roles apply. For the KWin compositor, explicit `--gpu`
overrides the profile's `plasma_gpu`, then `PLASMA_GPU_DEFAULT` applies. An
explicit per-display role in an add clause overrides the stream role for that
display. Availability and installed helper policy are checked before lifecycle
changes.

`--plasma-only` applies to `start` or `restart` on the scope backend and omits
Sunshine. It cannot be combined with a selected display set. `--verbose` can
appear before or after the command. The `--session-backend` option can also be
placed before or after the lifecycle verb.

## Diagnostics and utility commands

| Command | Purpose and limits |
| --- | --- |
| `plasmactl doctor [--fix] [--verbose]` | Check binaries, TTY/login, DRM, Plasma units, tmux and Sunshine. For a valid managed run, DRM reports its recorded compositor GPU. `--fix` clears only validated prior-boot scope state and eligible failed Plasma unit markers. |
| `plasmactl session-check` | Check logind identity and user-systemd conflicts before a new scope execution; does not activate a TTY or prove DRM access. |
| `plasmactl status` | Inspect the recorded managed execution; a ready process/listener does not prove capture or Moonlight input. |
| `plasmactl detect-gpu` | Print the DRM card and driver map and the selected target. |
| `plasmactl gpu-assert` / `confirm-gpu [igpu|dgpu|auto]` | Inspect the selected GPU, KWin environment and Sunshine device evidence. `confirm-igpu` and `confirm-dgpu` are aliases. |
| `plasmactl headless-check` | Inspect connectors and report whether any KMS output is connected; does not change kernel configuration. |
| `plasmactl headless-edid status` | Show connectors, EDID size and installed firmware files. |
| `plasmactl headless-edid params [CONNECTOR]` | Print suggested kernel parameters; does not install EDID or edit the bootloader. |
| `plasmactl headless-edid capture [CONNECTOR] [FILE]` | Capture a connected connector's EDID to `/usr/lib/firmware/edid/FILE` (requires sudo). |
| `plasmactl headless-edid install-limine [CONNECTOR] [FILE]` | Install the selected EDID integration for Limine; review the output and retain a rollback copy. |
| `plasmactl logs [start|stop|last|sunshine|plasma|systemd|all] [LINES]` | Read controller logs, tmux output, or the user journal. A non-positive line count uses the default last 100 lines where applicable. |
| `plasmactl debug` | Write and print a diagnostic snapshot under the configured debug directory. Review it before sharing because it contains local configuration and session details. |
| `plasmactl sanity` | Run the broad post-start sanity checks. |
| `plasmactl list` | List login sessions, tmux, DRM, processes, services and managed state. |
| `plasmactl attach` | Attach to the configured tmux session; requires that it already exists. |
| `plasmactl cleanup` | Remove legacy PID/device cache files only when no scope state or managed lock conflict exists. It does not stop an execution. |
| `plasmactl setup --user` | Create absent user configuration and Sunshine assets; existing files are preserved. |
| `plasmactl config-snapshot` | Print the effective controller and Sunshine configuration paths and settings. |
| `plasmactl config-template` | Write an optional JSON overlay template; review before enabling it. |
| `plasmactl sunshine-safe` / `sunshine-profiles` | Generate the named Sunshine encoder configuration assets. These are distinct from display-set profiles. |
| `plasmactl bootstrap plan|install|configure` | Use `plasmactl bootstrap --help` for installer options; install/configure create user assets and never configure getty auto-login. |

`--fix` is a narrow repair flag, not a general reset. If doctor reports no
session for the configured TTY, inspect the getty journal and establish the
local getty/PAM login first. `--fix` does not restart getty because that can
terminate the current local TTY session, and authentication policy is
host-specific. The login-shell hook runs only after login succeeds. If the host
uses interactive login, log in on that TTY; for unattended boot, configure the
reviewed per-TTY auto-login and login-shell hook described in
[INSTALLATION.md](INSTALLATION.md#boot-recovery). A failed unit with a live
`MainPID`, a current managed run, an invalid state record, or an active desktop
graph is left untouched.

## Boot and recovery

`plasmactl autostart` is intended for a login-shell hook on the configured
physical TTY. It validates the local TTY, logind session, UID and seat before
starting. It creates the configured tmux session if needed. A healthy current
execution is left alone; a validated record from an earlier boot is removed
without contacting systemd or signalling processes. An invalid or unhealthy
current-boot record is preserved for review.

Automatic boot recovery requires both a per-TTY getty auto-login and a login
shell hook that runs `plasmactl autostart`. These host changes are not applied
by normal user bootstrap. Auto-login gives anyone with physical access to that
TTY an unlocked account session; use a dedicated physical security boundary and
do not enable it on a remote/network console.

`doctor` is diagnostic. `doctor --fix` can remove a structurally valid scope
record from a previous boot and clear eligible failed Plasma unit state when
no managed execution is active. It cannot create a logind session, configure
getty/PAM, restart getty, repair a missing login-shell hook, activate an absent
physical seat, or prove GPU access and video capture. If doctor reports no
session for the configured TTY, inspect `journalctl -b -u getty@<TTY_NAME>.service`,
repair the getty/PAM login and rerun doctor. Once the local login exists, the
autostart hook can start the last successful profile.

## Validation and common rejection cases

- Unknown, empty, or ambiguous profile selectors fail before lifecycle work.
- A malformed display-set file or a profile with an empty stream list is
  rejected; the profile is not silently replaced with a default.
- Duplicate profile selectors, multiple lifecycle verbs, or conflicting
  profile selectors are rejected.
- `stop` does not accept `--gpu`, `--add-display` or `--remove-display`.
- `--temporary` is rejected outside `display gpu` and `display default`.
- A scope state record with the wrong UID, malformed schema, or uncertain
  ownership is preserved for review.
- Restart stops the existing managed execution before starting the replacement.
  If stop cannot prove ownership, restart does not proceed to start.

The global `--help` page gives a short command map. `plasmactl <command> --help`
prints that same map; this guide is the detailed reference.
