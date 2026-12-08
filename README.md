# plasma-sessionctl (`plasmactl`)

Bash controller for KDE Plasma Wayland sessions and Sunshine streaming, with selectable GPU roles.

Current release: [v0.5.1](https://github.com/zDiazG/plasma-sessionctl/releases/tag/v0.5.1). New bootstrap configurations select the managed backend; existing legacy configurations remain supported. Managed Plasma and Sunshine streaming have operator acceptance on one Intel iGPU setup; other deployments need their own acceptance checks.

![Shell](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnubash&logoColor=white)
![Platform](https://img.shields.io/badge/platform-Linux-informational)
![Desktop](https://img.shields.io/badge/desktop-KDE%20Plasma%20Wayland-blue)
![Streaming](https://img.shields.io/badge/streaming-Sunshine-orange)
![License](https://img.shields.io/badge/license-GPL--3.0-blue)

`plasmactl` selects a DRM GPU, launches Plasma from an existing TTY/tmux setup,
and coordinates Sunshine. The opt-in `systemd-scope` backend records session and
unit identities; the legacy backend still uses process discovery and UID-wide
cleanup. These backends have different safety and privilege contracts.

See [SPEC.md](SPEC.md) for the implemented interfaces and limits, and
[docs/INSTALLATION.md](docs/INSTALLATION.md) for preparation, installation,
activation and recovery. A running unit or an open TCP port does not establish a
working Moonlight stream.

---

## Table of Contents

- [About](#about)
- [Requirements](#requirements)
- [Installation & Sudoers](#installation--sudoers)
- [Usage & Commands](#usage--commands)
- [Detailed command reference](docs/COMMANDS.md)
- [Configuration (`plasmactl.conf`)](#configuration-plasmactlconf)

---

## About

Running a remote streaming desktop with KDE Plasma Wayland and Sunshine on multi-GPU setups (e.g. Intel iGPU + AMD/Nvidia dGPU) or headless nodes introduces a few recurring issues:

1. **GPU Binding & Interference**: KWin or Sunshine may bind to the discrete GPU during idle desktop streaming, wasting power or locking device nodes needed by passthrough/secondary tasks.
2. **Headless Display Output**: Plasma Wayland requires an active KMS connector/EDID to spawn display outputs.
3. **Session Lifecycle & Clean Termination**: Starting Plasma manually inside a headless session can leave orphaned processes (`kwin_wayland`, `sunshine`, `systemd-run` transient units) if interrupted.
4. **Privilege & Multi-User Safety**: Session commands must run strictly scoped under the target user (`REAL_USER`), preventing cross-user session termination on shared hosts.

### Current behavior

- Scope GPU selection passes `KWIN_DRM_DEVICES` and the matching `KWIN_RENDER_NODES` to Plasma. This selects the compositor's display and render devices; it does not restrict every process's device access. Legacy launch sets only the display selector.
- The managed Sunshine candidate uses a fixed system service under the desktop UID with a DRM device allowlist. The restriction covers that service and its children.
- The scope backend records launcher/native-unit identities and stops the recorded Sunshine before desktop teardown. The default legacy backend retains UID-wide process cleanup.
- Scope starts preserve existing Sunshine profiles and application lists. Explicit profile-generation commands can replace those assets.
- One Sunshine instance streams one output. Optional extra displays (scope backend) add a virtual KWin output and a second managed Sunshine instance per output; see [Extra displays](#extra-displays). Sunshine instances or virtual outputs started by hand stay outside `plasmactl` ownership.
- EDID/bootloader operations are separate commands and require a host-specific recovery plan.
- Legacy GPU diagnostics inspect processes, journals and descriptors. They have not been migrated to the managed Sunshine identity and can be inconclusive.

---

## Requirements

- **OS**: Linux with `systemd`, `loginctl`, and `chvt`.
- **Desktop**: KDE Plasma Wayland (`startplasma-wayland`, `kwin_wayland`).
- **Streamer**: Sunshine (`sunshine`).
- **Session Manager**: `tmux`.
- **Extra displays** (optional): `krfb` (`krfb-virtualmonitor`) and `kscreen-doctor`, plus the extended Sunshine helper from this release.
- **Privileges**: reviewed caller-specific helper policy for the scope backend. The legacy unrestricted sudoers grant is retired.
- **Scope backend**: `jq`, `busctl`, `systemd-run` and `flock`; Python 3 for the managed Sunshine helper. Installed native Plasma units and an existing login/tmux session are required.
- **Legacy JSON overlay**: optional `jq`. Only the observed systemd/Plasma combination has runtime evidence; other versions need validation.

---

## Installation & Sudoers

Start from a complete checkout. Bash, coreutils and Python 3.10+ are the
bootstrap prerequisites:

```bash
git clone https://github.com/zDiazG/plasma-sessionctl.git
cd plasma-sessionctl
./install.sh plan
./install.sh install --dry-run --install-deps
# Apply only after reviewing the plan:
./install.sh install --install-deps
```

`install.sh` is a Bash launcher for the same bootstrap exposed through
`./plasmactl bootstrap`. Dependency installation supports Arch/CachyOS with
`pacman` and existing configured repositories. An unavailable Sunshine package
stops installation; the bootstrap does not add repositories, invoke AUR helpers,
refresh databases alone or perform an implicit system upgrade. Other systems
need manual dependency preparation and explicit `--skip-dependencies`.

### CLI and setup responsibilities

The central lifecycle CLI remains Bash. Python standard-library tools handle
structured discovery, per-user installation and privileged integration. Default
`plan` and explicit `--dry-run` do not source user configuration, create files,
install packages or activate services.

| Entry point | Responsibility |
| --- | --- |
| `./install.sh plan` / `plasmactl bootstrap plan` | Report dependencies, available environment evidence and missing configuration |
| `plasmactl bootstrap install` | Install a versioned user CLI and create absent config/profile/app assets |
| `plasmactl bootstrap configure` | Create only absent user assets; preserve existing configuration and pairing |
| `plasmactl bootstrap integration prepare` | Render the reviewed helper, policy, service and sudoers bundle |
| `plasmactl bootstrap integration install` / `rollback` | Explicit privileged integration operations; never activate services |
| `plasmactl doctor` / `session-check` / `status` | Prerequisite, conflict and runtime diagnostics |

The default user prefix is `~/.local`; ensure `~/.local/bin` is on your PATH.
The installed entry point links to a self-contained versioned tree, so bootstrap
continues to work after the source checkout is moved. Existing CLI replacement
requires `--replace-cli` and retains the previous entry point in a private receipt.
`--no-configure` installs only the CLI. Keep receipts for recovery.

New bootstrap configuration selects the managed backend and iGPU with fallback
disabled. Existing shell/JSON configuration, profiles, apps and credentials remain
unchanged and may select different behavior. `--install-deps` is explicit;
package transactions are handled by pacman and are not rolled back by the user
CLI installer. No bootstrap command prepares a getty, logs in a user, activates
Plasma, disables existing Sunshine autostart or initializes passwords/pairing.

Follow [the installation guide](docs/INSTALLATION.md) for those reviewed setup
steps and integration recovery. Some diagnostics still use legacy discovery;
see [the diagnostic limits](#gpu-selection-and-evidence-limits).

The older `setup --user`, `sunshine-safe` and `sunshine-profiles` commands still
regenerate profile assets; back up customizations before using them. Prefer
`bootstrap configure` for creation without replacement. Legacy `setup --system`
is retired.

---

## Usage & Commands

### Subcommands

```bash
plasmactl bootstrap plan        # Inspect installation needs without mutations
plasmactl bootstrap configure   # Create absent configuration/assets only
plasmactl start                 # Start using the configured backend and Sunshine setting
plasmactl start --profile desk  # Start a named display set
plasmactl restart --profile desk --remove-display 2  # Change this activation only
plasmactl profile desk gpu dgpu       # Save the default Sunshine stream GPU
plasmactl profile desk graphics dgpu  # Save the KWin compositor GPU
plasmactl autostart             # Idempotent boot hook for the configured local TTY
plasmactl --igpu start          # Select the integrated GPU role
plasmactl --dgpu start          # Select the discrete GPU role
plasmactl stop                  # Stop using the recorded/configured backend
plasmactl restart               # Stop active session and start a new one
plasmactl status                # Inspect backend state; does not prove streaming
plasmactl display add           # Add a virtual output and its own Sunshine stream (scope backend)
plasmactl display list          # List extra displays and their state
plasmactl display remove 1      # Stop one extra display (or: remove all)
plasmactl display firewall      # Print firewall rules for the recorded displays
plasmactl display default       # Bring up displays 1 and 2 on their configured GPUs
plasmactl display gpu 1 toggle  # Move display 1 between iGPU and dGPU encoding
plasmactl session-check         # Inspect login and user-unit prerequisites for a new execution
plasmactl sanity                # Validate binaries, DRM nodes, TTYs, and permissions
plasmactl detect-gpu            # Auto-detect available iGPU and dGPU cards and drivers
plasmactl confirm-gpu igpu       # Legacy GPU diagnostic (alias: confirm-igpu)
plasmactl confirm-gpu dgpu       # Legacy GPU diagnostic (alias: confirm-dgpu)
plasmactl setup --user          # Prepare user configuration and profiles
plasmactl debug                 # Print detailed runtime environment diagnostics
```

Profiles group `main` and extra stream slots without changing the per-display
management commands. A profile can select the KWin compositor role separately
from the Sunshine stream roles. A successful profile activation becomes the
default for a later bare `start` or `restart`; `--add-display` and
`--remove-display` affect that invocation without editing the stored profile.
Stop can target the full execution, a profile, `main`, or one stream with
`stop profile NAME`, `stop main`, or `stop display N`. See the
[command reference](docs/COMMANDS.md) for
accepted aliases, option order and edge cases.

`doctor` reports the state of the managed Plasma session units and returns
nonzero when a critical check fails. `doctor --fix` removes a validated scope
record from an earlier boot and clears eligible failed Plasma unit state when
no managed execution or active desktop remains. It does not configure getty or
PAM, create a logind login, or restart getty. Restarting getty can terminate the
current local TTY session, and the authentication policy belongs to the host.
If it reports no session for the configured TTY, inspect that getty's journal
and establish the local getty/PAM login; the `plasmactl autostart` hook runs
only after login succeeds. Automatic boot
recovery requires both per-TTY auto-login and `plasmactl autostart` in the local
login-shell hook.
Auto-login means physical access to that TTY grants the account session. See
[installation and recovery](docs/INSTALLATION.md#boot-recovery).

`session-check` queries logind and the user systemd manager. It returns `0` when
its known prerequisites are clear, `1` when it detects a conflicting desktop or
active desktop unit, and `2` when required state is unavailable, incomplete or
failed. If both conflict and unavailable state occur, `2` takes precedence.
It does not activate a TTY, start units or stop processes. It checks login types
and four desktop units; standalone compositors may require additional detection.
A successful check does not prove scope launch, GPU access or streaming works.
The default legacy backend has not migrated to this ownership model.

### Experimental scope backend

The opt-in `systemd-scope` backend manages Plasma and includes a candidate
Sunshine integration through a restricted installed helper. The default remains
`legacy`, whose existing UID-wide shutdown behavior has not been removed.

After reviewing the target TTY, GPU and recovery path, a controlled runtime probe
can use these commands from this checkout:

```bash
./plasmactl --session-backend=systemd-scope --plasma-only --gpu=igpu start
./plasmactl status
./plasmactl stop
```

Start may activate the configured physical TTY. This backend runs as the desktop
user and attempts activation without an interactive password prompt. It requires
`jq`, `busctl`, `systemd-run`, `flock`, the installed native Plasma units and the
configured tmux session. It creates a dedicated detached tmux window and passes
arguments directly, without injecting commands or Ctrl-C into an existing pane.

The private `scope-session.json` state records the boot, login, GPU, scope and
unit invocation identities. KWin and plasmashell require the execution marker,
login ID and GPU in their process environments. Auxiliary desktop units can
instead use their explicit desktop lifetime relationship and the pre-launch
active-unit baseline, including when MainPID is zero or /proc is protected.
Stop refuses changed invocations. It can refresh late desktop dependents only
while the recorded scope and both core process identities still match. An existing state
record routes stop/status through this backend even if the default configuration
is later changed; legacy start and cleanup cannot discard it.
After reboot, status reports a validated prior-boot record. Stop removes only
that record without contacting systemd or signalling processes, after which a
new managed start can proceed. Without a record, stop succeeds without runtime
actions so restart can continue to start. Malformed or foreign-UID records remain
for review; a failed stop prevents restart from starting a new execution.

Plasma and managed Sunshine start/status/restart/stop have been exercised on one
Intel/Plasma setup. A device-open probe confirmed that Sunshine's cgroup permits
the selected Intel nodes and denies the other GPU. KWin reported Intel rendering
and Sunshine initialized its Intel VAAPI H.264 encoder. The maintainer reported
working Moonlight video, audio and input over a wired LAN, with improved perceived
stability and occasional flicker when opening Plasma menus or Settings. This is
one observed workflow, not a measured performance or long-term reliability claim.
On KWin 6.8.1, the render selector also prevented KWin from retaining the other
GPU's render node. Older KWin releases may ignore that selector and need their
own descriptor checks.
Start checks the owned shell's Wayland socket before completing. Sunshine
readiness requires the recorded service invocation and TCP listeners held by its
main process. These checks do not prove video capture, encoding or Moonlight input.
Use `--plasma-only` to omit Sunshine. Known services enabled through graphical-session.target
must be disabled or explicitly runtime-masked first, otherwise start refuses
before desktop activation. Other custom desktop autostarts still require review.
Stop does not apply legacy console lock, TTY return or login/session termination
policies. Failed startup attempts rollback only for the execution created by that
attempt. Identity mismatches and unresolved partial states retain the record for
review. A rejected Sunshine configuration has exercised startup rollback on that
host; this does not cover every failure mode. Automatic native service restarts can change invocation IDs
and require review. Plasma can change other user-manager environment
values beyond the tracked session variables. These limits remain open work.

Lifecycle commands use a persistent kernel lock. Cleanup never unlinks that
lock file, and an active legacy PID lock is rejected. Use the same controller
version for all lifecycle operations; older versions do not understand the new
lock format. Reverting to an older controller requires an explicit migration
with all controllers stopped, rather than deleting a live lock.

#### Prepare managed Sunshine integration

Use [the installation guide](docs/INSTALLATION.md) to render and review a
caller-specific bundle. It contains the helper, fixed per-GPU units, policy and
sudoers, plus a separate installer/rollback command. It does not configure or
restart a getty. Initial support is one configured desktop UID per host. The
optional per-TTY boot hook is documented separately in
[boot recovery](docs/INSTALLATION.md#boot-recovery).

The managed Sunshine path is a development candidate. Isolated tests and unit
syntax checks do not establish capture, device enforcement or streaming.

### Extra displays

Optional and off by default. With a running managed Plasma execution,
`plasmactl display add [1-4] [WxH]` creates a virtual KWin output with
`krfb-virtualmonitor` and starts a second managed Sunshine instance that captures
only that output. One Plasma session, one clipboard and one set of applications
remain, so windows move between outputs. Moonlight sees the extra stream as one
more host in its normal profile: add `<host>:<port>` once, pair, then open
another Moonlight window and connect to it.

```bash
plasmactl display add                 # lowest free slot, DISPLAY_RESOLUTION (default 1920x1080)
plasmactl display add 2 2560x1440     # slot 2 at a chosen size
plasmactl display list
plasmactl display firewall 1          # rules to apply yourself; plasmactl never edits the firewall
plasmactl display remove 1            # or: remove all
plasmactl display default             # displays 1 and 2 (DISPLAY_DEFAULT_SET), each on its GPU
plasmactl display default igpu        # same, with display 1 moved to the iGPU (persisted)
plasmactl display gpu                 # effective GPU per slot and where the choice comes from
plasmactl display gpu 2 dgpu          # persist; restarts display 2 if it runs on the other GPU
plasmactl display gpu 1 toggle
plasmactl --temporary display gpu 1 igpu   # this activation only
```

#### Display sets

Define sets in `~/.config/plasmactl/display-sets.json`. Each entry has an ID,
a title and a list of streams. Use `"main"` for the physical output and
`"1"` through `"4"` for virtual slots. A set can omit the main stream.

```json
[
  {"id":"desk","title":"Desk","displays":["main","1","2"],"gpu":"dgpu"},
  {"id":"virtual","title":"Virtual only","displays":["1","2"],"gpus":{"2":"igpu"}}
]
```

The optional `gpu` sets the encoder role for the set. `gpus` overrides it
per stream. Use `profile <ID-or-title> gpu <igpu|dgpu|auto>` to change the set
default without restarting its streams. `auto` uses the ordinary defaults.
The compositor still follows `PLASMA_GPU_DEFAULT` and `--gpu`. Sunshine's
`normal`, `safe` and `performance` presets remain independent of display sets.

```bash
plasmactl profile desk
plasmactl start "Virtual only"
plasmactl --profile desk
plasmactl restart desk display add 3:igpu, 4 display remove 2 --verbose
plasmactl main
plasmactl display 2
plasmactl stop main
plasmactl stop display 2
plasmactl stop profile desk
plasmactl stop
```

Start, restart and profile selectors accept an ID or an exact title. Bare
`plasmactl`, `start` and `restart` use the last successful profile when
one is recorded. A full profile change with a running desktop uses `restart`.
Targeted starts and stops keep the current desktop and other streams.
`stop profile` stops the streams listed in that profile, and bare `stop`
shuts down the managed Plasma session. Inline additions and removals change
only that activation.

#### Encoding GPU per display

The primary encoder prefers the dGPU when the installed policy enables it.
Set `SUNSHINE_GPU_DEFAULT=igpu` to keep the primary on the iGPU. Each
extra slot encodes on its selected GPU. The virtual output and its capture
always stay on the session compositor; only the Sunshine encoder and its device
allowlist move. The four extra slots default to `dgpu`. Use `DISPLAY<N>_GPU=igpu` for
a slot on the iGPU. `display gpu <N> <igpu|dgpu|toggle>`
overrides a slot without editing files and restarts that display at its recorded
size when it runs on the other GPU. The choice is kept in
`~/.local/state/plasmactl/display-gpu.json` and wins over the config.

With `--temporary` the choice lives in the execution record only: `restart`
keeps it, while `stop` followed by `start` returns to the persisted or configured
role. A persisted choice clears a temporary one for the same slot. The dGPU role
needs the `dgpu` entry in `/etc/plasmactl/sunshine.json` and its unit template,
which the integration installer creates when it is prepared with `--dgpu <PCI address>`.

Switching the GPU rewrites only the `adapter_name` line of
`plasmactl-display<N>.conf`; other edits in that profile are kept. Frames are
composed on the iGPU and copied to the dGPU for encoding; that copy has a cost
that has not been measured.

Each slot uses its own port block (`DISPLAY_PORT_BASE + 1000 * slot`; slot 1 is
48989 by default), its own pairing and state, and a generated profile
`~/.config/sunshine/plasmactl-display<N>.conf` that is never overwritten. The
helper keeps the same device allowlist as the primary service. Limits:

- The primary profile must capture through KWin: `capture = kwin` and `output_name = <primary output>` (for example `HDMI-A-1`). KMS capture only knows real connectors, so it maps absolute mouse input over the primary output alone, while KWin spreads an absolute pointer over the whole extended desktop. With KMS the cursor lands on the virtual output from about the middle of the primary window. `display add` refuses to continue until the profile is fixed; `DISPLAY_ALLOW_PRIMARY_KMS=true` skips the check. Edit the profile by hand, because `plasmactl` never rewrites an existing one.
- `display add` also arranges the outputs: real outputs start at 0,0 and extra outputs follow to their right in slot order, because KScreen can otherwise place the new output on the left.
- In Moonlight's absolute (remote desktop) mouse mode each window controls only its own output, so the pointer cannot cross from one window to the other. To cross, switch the window to relative (game) mouse mode and capture the pointer, or move windows with the keyboard (Meta+Shift+Arrow).
- One stream carries the desktop mix. The primary owns audio when active and enabled. Otherwise the lowest active extra slot owns it. Ownership changes can reconnect an extra Sunshine stream while its virtual output stays up.
- The Sunshine web UI of each stream asks for its own first username and password. Generated profiles allow its origin on `localhost`, `127.0.0.1` and the host's LAN address at creation time; after an address change, update `csrf_allowed_origins` in that profile.
- Run `display firewall` and open the ports from the client network only. A running slot keeps the port block it started with even if `DISPLAY_PORT_BASE` changes later.
- `display list` exits non-zero when a slot's output was replaced or its Sunshine is not listening on its recorded ports.
- Bare `stop` removes extra displays first. A profile restart recreates its selected streams. Without a selected profile, use `display default` to restore the configured extra slots.
- After stopping a managed execution, `plasmactl` clears a failed state only
  for a recorded unit whose invocation still matches and has no live process.
  This lets a later start pass preflight without clearing an unrelated service
  failure.
- Two Moonlight windows can share one client profile, but a window that was open
  before the new host was added may not know it. Restart that window if the host is missing.
- Moonlight does not choose a client monitor for a window; place windows with the client's window rules.
- Deleting `~/.config/sunshine/sunshine_state_display<N>.json` gives that slot a new host identity and drops its pairing. Moonlight then reports an unexpected host until you remove the old entry and pair again.
- `display add` tries to add a bottom taskbar on the new output, and `display remove` tries to remove it. Both are best effort. Plasma can drop the panel after the add (the controller checks again once Sunshine is up and re-adds it), and a removal can leave an orphaned panel that crashes plasmashell on its next start. If `display remove` reports that the taskbar was not removed, it keeps the output up on purpose. Remove the panel in the panel settings, then retry. When KWin never showed the output, `display remove` skips the panel and stops the unit; when `kscreen-doctor` cannot be queried, it keeps the unit and record so you can retry. If `plasmashell` crashes or shows a panel on a missing screen, delete that panel in the panel settings.
- If systemd restarts plasmashell (for example after a crash), the next `plasmactl` command re-adopts the new invocation, but only while the process still carries this run's markers. Any other unit with a changed invocation is still refused.
- Clipboard sync is not part of Moonlight or Sunshine. Use a session-level tool such as KDE Connect;
  one clipboard serves every output.

Add, remove, `restart` and re-add were exercised on one Intel iGPU host with
Moonlight 6.2 on a second machine. Two 1080p60 streams (primary H.264, extra
HEVC) ran together with hardware encode on the iGPU and the extra stream's
service held to the closed device policy. Frame rate, latency and long-term
reliability were not measured. On a host with an Intel iGPU and an AMD dGPU,
the dGPU role was exercised at the service level: `display gpu` moves, the
`--temporary` carry over `restart`, and `display default` brought each slot up
on its role with its listeners. A Moonlight stream encoded on the dGPU and the
cost of the cross-GPU frame copy were not measured.

### Flags

- `--igpu` — Force session to run on the Integrated GPU (iGPU).
- `--dgpu` — Force session to run on the Discrete GPU (dGPU).
- `--gpu=<role>` — Select `igpu`, `dgpu` or `auto`; managed Sunshine requires an explicit role.
- `--verbose` — Enable verbose debug logging output during execution.
- `--session-backend=legacy|systemd-scope` — Select the lifecycle backend.
- `--plasma-only` — Omit Sunshine for scope `start` or `restart`.
- `--temporary` — With `display gpu <N> <role>` or `display default <role>`, apply the GPU choice to the current execution only.
- `--fix` — Auto-apply fixes where applicable (used with `sanity`).
- `-h`, `--help` — Show CLI help reference.

`-v` means verbose. `--config`, `--version`, `version`, `up` and `down` are not implemented. The help banner includes the script version.

### Sunshine streaming profiles

Pre-configured templates are located in the `sunshine/` directory:

- `plasmactl-performance.conf` — High bitrate (20 Mbps), VAAPI hardware encoding, lower quantization parameter (`qp=14`), KMS capture.
- `plasmactl-safe.conf` — Fallback profile using software encoding and conservative bitrate parameters for troubleshooting.
- `plasmactl-apps-performance.json` / `plasmactl-apps-safe.json` — Application rules with standard launch shortcuts for **Desktop** and **Steam Big Picture** (`setsid steam -gamepadui`).

### GPU selection and evidence limits

`confirm-gpu`, `confirm-igpu`, `confirm-dgpu` and `gpu-assert` still use legacy
unit/process discovery. They are not acceptance checks for a managed Sunshine
run. Prefer its recorded unit and invocation when collecting future runtime
evidence.

`KWIN_DRM_DEVICES` expresses the intended compositor selection. Open DRM
file descriptors show observed handles at one instant; missing or inaccessible
handles are inconclusive. A permission error alone does not identify which
access control caused it. Confirming device policy requires checking the unit
policy and an authorized runtime probe. Confirming streaming requires observed
video, encoding and client input.

Missing journal or `/proc` access should be reported as missing evidence.
Do not restore broad sudoers grants to make diagnostics pass. Client GPU logs
refer to client decoding hardware; idle host utilization also does not identify
the encoder selected during a stream.

---

## Configuration (`plasmactl.conf`)

`plasmactl` reads settings from `~/.config/plasmactl.conf` (sourced Bash assignments) and optionally merges JSON overlays from `~/.config/plasmactl/config.json`.

### Shell configuration

```bash
# Session & TTY Defaults
SESSION=plasma
TTY_NAME=tty2
ACTIVATE_TTY_ON_START=true
REQUIRE_ACTIVE_TTY_ON_START=true

# Stop Behavior & Locks
LOCK_TMUX_ON_STOP=true
KILL_TMUX_ON_STOP=false
TERMINATE_TTY_SESSION_ON_STOP=false
RETURN_TTY_ON_STOP=true
RETURN_TTY_NAME=tty2

# GPU Policy & Driver Filtering
PLASMA_GPU_DEFAULT=igpu
PLASMA_GPU_ALLOW_FALLBACK=false
PLASMA_GPU_IGPU_DRIVERS="i915 xe"
PLASMA_GPU_DGPU_DRIVERS="amdgpu nvidia nouveau"
PLASMA_DRM_DEVICE=auto
PLASMA_DRM_DRIVER_ORDER="i915 xe amdgpu"

# Headless & Display Output
HEADLESS_MODE=none                    # none | kernel-forced-edid | vkms
HEADLESS_FORCE_OUTPUT=HDMI-A-1
HEADLESS_FORCE_MODE=1920x1080@60
HEADLESS_EDID_FILE=edid_1080p.bin
REQUIRE_CONNECTED_OUTPUT_ON_START=true

# Sunshine Integration & Transient Unit Policy
SUNSHINE_START_MODE=systemd-run       # systemd-run | tmux | systemd | auto
SUNSHINE_PROFILE=performance          # performance | safe
SUNSHINE_IGPU_LIBVA_DRIVER_NAME=iHD
SUNSHINE_UDP_PORTS="47998 47999 48000 48002 48010"
SUNSHINE_SYSTEMD_ISOLATE_DRI=true
SUNSHINE_SYSTEMD_ASSERT_MODE=journal

# Extra displays (scope backend)
DISPLAY_RESOLUTION=1920x1080          # default size for display add
DISPLAY_ALLOW_PRIMARY_KMS=false        # true skips the primary capture check
DISPLAY_PORT_BASE=47989               # primary Sunshine port; slot N uses base + 1000 * N (base <= 61514)
DISPLAY1_GPU=dgpu                     # encoding GPU per slot (igpu|dgpu); `display gpu` overrides
DISPLAY2_GPU=dgpu
DISPLAY3_GPU=dgpu
DISPLAY4_GPU=dgpu
DISPLAY_DEFAULT_SET="1 2"             # slots started by `display default`
WAIT_DISPLAY_OUTPUT=15                # seconds to wait for KWin to report the output
KRFB_VIRTUALMONITOR_BIN=/usr/bin/krfb-virtualmonitor
KSCREEN_DOCTOR_BIN=/usr/bin/kscreen-doctor
```

### JSON overlay (`config.json`)

If `jq` is available, `plasmactl` can load configuration options from `~/.config/plasmactl/config.json`:

```json
{
  "drm": {
    "gpu_default": "igpu",
    "gpu_allow_fallback": false,
    "require_connected_output_on_start": true
  },
  "sunshine": {
    "profile": "performance",
    "start_mode": "systemd-run",
    "systemd": {
      "isolate_dri": true,
      "assert_mode": "journal"
    }
  }
}
```

---

## License

Licensed under GNU General Public License v3.0 or later. See [LICENSE](LICENSE).
