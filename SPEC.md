# Session lifecycle contract

Status: implemented development candidate. Plasma/managed Sunshine lifecycle,
Intel VAAPI initialization, device enforcement and one startup rollback scenario
have runtime evidence on one Intel setup. The maintainer reported working
Moonlight video/audio/input over a wired LAN, with occasional menu/Settings
opening flicker. Quantitative latency, loss and long-term reliability remain
unmeasured. This file describes current behavior, including its
limits; it does not certify deployment readiness.

## Supported boundary

The initial scope backend supports one graphical desktop per UID and one
configured managed Sunshine UID per host. It requires an existing seat0 TTY
login, tmux session and native Plasma user units. It does not create a PAM/login
session, configure autologin or prepare a getty.

SSH and independent background processes may coexist. Two complete graphical
desktops sharing a UID are unsupported because they share the user manager,
desktop unit names and session bus. The installer refuses to replace another
UID's managed policy and checks all managed Sunshine services for activity.

| Behavior | `legacy` | `systemd-scope` |
| --- | --- | --- |
| Default selection | Yes | Explicit configuration or CLI flag |
| Desktop identity | Process/session discovery | Boot, login, run and unit invocation record |
| Desktop shutdown | Includes UID/name-wide signals | Recorded native units and launcher scope |
| Sunshine | Legacy systemd-run/user-service/tmux modes | Fixed installed system service through helper |
| TTY return/console lock/logout settings | Existing legacy behavior | Not implemented |
| Automatic fallback on helper failure | Not applicable | None |

One Sunshine instance captures one output and serves one app at a time. Extra
display streams therefore use one additional managed instance per output (see
"Extra display streams"). Sunshine instances or virtual outputs started by
other means remain unmanaged: `stop` does not signal them and they have no
device allowlist.

The retired `setup --system` command returns failure before its former getty,
shell-profile and sudoers mutations. `setup --user` remains a profile-generation
command and can replace existing generated profiles/apps.

## Configuration and CLI

Defaults that expose environment overrides are loaded first, followed by
`~/.config/plasmactl.conf`, the optional JSON overlay at
`~/.config/plasmactl/config.json`, then recognized explicit CLI overrides.
The shell configuration is sourced as the desktop user, so it is executable
configuration. It is never sourced by the root helper.

JSON requires an object; malformed configuration fails initialization. JSON
support can be controlled through `PLASMACTL_USE_JSON_CONFIG`. Without `jq`,
the legacy optional overlay can be skipped; the scope backend requires `jq`.
Help currently loads configuration and initializes directories too.

`--fix` is a compatibility flag. Diagnostics do not implement automatic repairs.

Recognized lifecycle flags include `--session-backend=legacy|systemd-scope`,
`--gpu=igpu|dgpu|auto`, `--igpu`, `--dgpu` and `--verbose`/`-v`.
`--plasma-only` is valid only for scope start/restart. Managed Sunshine requires
an explicit `igpu` or `dgpu` role. There is no config-file CLI flag or version
subcommand/flag; help displays the version.

Scope starts preserve existing Sunshine profiles/apps. Missing generated
profiles are published without overwriting existing files. New managed profiles
use mandatory WAN encryption; existing configuration retains its settings.
`normal` uses `sunshine.conf`, `safe` uses `plasmactl-safe.conf`, and
`performance` uses `plasmactl-performance.conf` under `~/.config/sunshine`.
Managed mode rejects custom Sunshine arguments and configuration paths.

## Bootstrap interface

`install.sh` and the first-position `plasmactl bootstrap` command enter the same
Python 3.10+ standard-library tool. Lifecycle remains Bash; the existing root
helper/installers remain Python. Bootstrap dispatch happens before user config,
user-context discovery and directory initialization. A malformed or executable
user shell/JSON config cannot block or execute through bootstrap plan.

- `plan`, the default action, emits a read-only JSON report.
- `install --dry-run` and `configure --dry-run` emit that report without mutation.
- `install` publishes a self-contained content-versioned user CLI and initializes
  absent configuration. It refuses existing CLI replacement without explicit
  `--replace-cli`, preserving previous data in a private receipt.
- `configure` creates absent assets without replacing operator files.
- `integration prepare|install|rollback` forwards arguments to the existing
  reviewed tools, without implicit privilege escalation or service activation.

Package installation requires explicit `--install-deps`, supports existing
Arch/CachyOS pacman repositories and rejects unavailable packages. Database-only
refresh, implicit full upgrades, AUR helpers and repository creation are excluded.
`--skip-dependencies` is an explicit manual-dependency path for other environments.
No credentials are accepted as arguments, generated, reset or printed. Bootstrap
reporting is not full runtime health: `session-check`, selected-unit status and
actual streaming acceptance remain separate checks.

Only absent bootstrap assets use secure new defaults. Existing overlays and
profiles retain their behavior. User installation is atomic per published file,
not one atomic package/configuration transaction. Package-manager effects are
not rolled back; partial configuration failure retains the published CLI and its
recovery receipt. Automatic user-CLI rollback/uninstall remain follow-up work.

## Identity, start and recovery

The private `~/.local/state/plasmactl/scope-session.json` records schema, UID,
boot/run IDs, live login/TTY, selected GPU, launcher scope, baseline active units,
tracked environment values and unit InvocationIDs. It is JSON data, not shell
code. Runtime state is not portable across boots/users.

Start refuses an existing record, competing desktop or unowned active native
unit. Duplicate start is a refusal, not idempotent success. Known native Sunshine
graphical-session autostart must be disabled or explicitly masked before start;
custom autostarts still require operator review.

Pre-existing auxiliary services in the pre-launch active baseline are excluded
from adoption and explicit stop requests. Active Plasma services and desktop
targets still prevent startup. Stopping a target can affect its PartOf services.

The launcher receives a fresh tmux pane and a scope named
`plasmactl-plasma-<run>.scope`. KWin/plasmashell require exact run/login/GPU
process markers. Other desktop graph members require explicit membership and
absence from the pre-launch active-unit baseline when process inspection is
unavailable. Native units are not assumed to live inside the launcher scope.

Start requires active core native units and the owned shell's Wayland socket.
Managed Sunshine additionally requires its recorded invocation and TCP listeners
held by the service's current MainPID. These are startup checks, not proof of
capture, encoder selection, rendering quality or Moonlight input. Status checks
recorded unit liveness and managed Sunshine listeners; it is not an end-to-end
health check.

Stop validates the recorded desktop set, stops the recorded Sunshine first,
then stops the desktop units with a bounded wait. Changed invocations, unknown
desktop dependents and denied queries retain state for inspection. Native
service restart recovery is not automatic. Restart starts a fresh execution
only after stop succeeds and preserves backend/GPU/Plasma-only intent. With no
record, stop succeeds without runtime actions, so restart proceeds to start.
Status reports the absence of a managed record and returns nonzero.

A structurally valid record owned by the current UID but carrying a different
boot ID is stale. Status reports it without querying current units. Stop removes
only that state file and does not signal units, processes, Sunshine, or restore
the previous boot's user-manager environment. Malformed and foreign-UID records
remain untouched for manual review.

Failed start attempts clean up only their own identified execution and preserve
the original failure status. Cleanup can remain partial when ownership cannot
be proved. Tracked user-manager environment values are restored only if their
current values still match this execution's captured values. This is a whitelist,
not a complete rollback of every side effect Plasma can produce.

Lifecycle operations share a persistent `flock` inode. Cleanup does not unlink
it, and long-lived user command children close the inherited lock descriptor.
Do not mix controller generations or delete a lock while a controller is active.

## Privileged Sunshine interface

Scope launch sets both `KWIN_DRM_DEVICES` and the selected GPU's canonical
`KWIN_RENDER_NODES`. The latter limits render-device discovery on the observed
KWin 6.8.1 release. It is included in tracked environment restoration. These
compositor settings do not grant a device-access guarantee for arbitrary desktop
applications or KWin versions that ignore the render selector.

The installed `/usr/local/libexec/plasmactl-sunshine` derives the desktop UID
from sudo and accepts only:

```text
check  RUN ROLE
start  RUN ROLE SESSION WAYLAND PROFILE
status RUN ROLE
stop   RUN ROLE INVOCATION
```

Run/invocation IDs are 32 lowercase hex characters. Roles, profiles and display
identifiers have fixed validation rules. The caller cannot supply an executable,
unit name, arbitrary device path or systemd property. Root-owned policy maps
roles to stable PCI addresses. Configuration and its fixed user-owned directory
components must be non-symlink paths without group/other write access. Files
referenced from inside Sunshine configuration remain an operator responsibility.

Privilege wrappers request the intended operation with `sudo -n` directly and
preserve its failure status. They require no permission for an unrelated
`sudo true` precheck.

The service name is `plasmactl-sunshine-u<uid>-<role>@<run>.service`.
Its root-private environment record lives under `/run/plasmactl`. Sunshine runs
as the desktop UID with `DevicePolicy=closed` and explicit card/render/uinput
access. There are no added ambient capabilities; required packaged binary
capabilities must already exist. This restricts the service cgroup, not every
process owned by the user. Automatic Sunshine restart is initially disabled.

## Extra display streams

`plasmactl display add|remove|list|firewall|gpu|default` exists only for the scope
backend with managed Sunshine. Slots 1 to 4 are allowed. Each slot owns:

- a transient user unit `plasmactl-display-<run>-<slot>.service` running
  `krfb-virtualmonitor --name plasmactl-d<slot>`, which creates the KWin output
  `Virtual-plasmactl-d<slot>`. The output exists only while that unit runs;
- a managed Sunshine system unit using the existing template with instance
  `<run>-s<slot>`, the fixed profile `display<slot>` (file
  `plasmactl-display<slot>.conf`) and its own state, credentials and ports;
- a `displays` entry in `scope-session.json` with both unit invocations, port,
  resolution and encoding GPU role (`gpu_role`). The record is written before any resource is created, so a failed
  add rolls back only what it recorded.

The helper accepts the `-s<slot>` suffix and requires the matching fixed
profile. The helper verifies the active permitted login and the Wayland peer
against the managed desktop run before starting Sunshine. Extra streams can
start without primary Sunshine. Each instance keeps the closed device
allowlist for its encoder role. Root run records and invocation checks govern
status and stop.

Display-set profiles select membership and encoder defaults, with optional
role overrides per stream. The controller resolves a full activation before
changing runtime and persists the profile ID only after a successful start or
restart. Targeted operations use the existing desktop and its recorded stream
identities. Bare stop tears down the full managed execution.

Absolute pointer devices span KWin's whole desktop. The Sunshine KMS backend
derives its desktop bounds from real DRM connectors only, so a primary stream on
KMS capture mis-scales absolute mouse input once a virtual output exists. Add
therefore requires the primary profile to use `capture = kwin` with a named
`output_name`, and refuses otherwise unless `DISPLAY_ALLOW_PRIMARY_KMS=true`.
After the output appears, add and remove set the layout: real outputs are
anchored at the origin and extra outputs follow to their right in slot order.

Each extra output is given a bottom taskbar through plasmashell scripting, placed
by geometry. Plasmashell applies screen and panel changes asynchronously and can
keep an orphaned panel after its screen disappears. The controller therefore
first checks that the output unit still has its recorded invocation, then asks
KScreen whether the output exists. If it exists, the controller removes the
panel, confirms the removal and refuses to stop the output if the removal is not
confirmed. If KScreen proves the output absent, no panel is touched. If KScreen
cannot be queried, the unit and record are kept. The invocation is checked again
immediately before the stop, because the panel removal can wait. After the output stops, it
removes panels bound to screens that no longer exist. This is best effort: an
add can lose its panel, and an orphan can survive. After Sunshine is ready, the
controller checks the panel once more and re-adds it if it is gone. A plasmashell
restart outside the controller changes its invocation. Only for
`plasma-plasmashell.service`, the controller records the new invocation when the
main process still carries the run's markers (run id, session id, GPU selection);
every other unit with a changed invocation is refused.

Ports of a new slot derive from `DISPLAY_PORT_BASE + 1000 * slot`: TCP base-5, base, base+1 and
base+21; UDP base+9, base+10 and base+11. Add refuses a slot whose ports already
listen. A recorded slot keeps its recorded port: readiness, `display list` and
`display firewall` use it even if `DISPLAY_PORT_BASE` changes later. The base is
limited to 61514 so slot 4 stays below 65536. `display list` returns failure when
a slot's output invocation changed or its Sunshine is not active on its recorded
invocation and listeners. The generated profile enables LAN encryption mode 1, WAN mode 2, no
controller. It is published only when absent; the controller updates the
audio mode when assigning the stream its role.

Stop and failed-add rollback stop a stream's Sunshine by recorded invocation
first, then its output unit, and refuse when either invocation changed. Session
stop removes all extra displays before the primary Sunshine. State from a
previous boot is cleared without signalling units. Profile restart recreates the selected streams. Without a profile,
`display default` brings up the configured `DISPLAY_DEFAULT_SET`.

Each slot has an encoding GPU role, `igpu` or `dgpu`, resolved in this order: a
temporary choice in the execution record (`display_gpu`, only while the
execution runs), the persisted choice in `display-gpu.json`, then
`DISPLAY<N>_GPU`. The virtual output and capture stay on the session compositor;
only the Sunshine unit role, device allowlist and the profile's `adapter_name`
change. `display gpu <N> <role>` rewrites only that `adapter_name` line and
restarts the slot at its recorded size when it runs on the other role. `restart`
carries temporary choices to the new execution; `stop` drops them. `plasmactl` never changes the firewall; `display firewall` prints
the rules. Sunshine instances share the desktop mix. The active primary
with audio enabled takes precedence. With no audio on the primary, the
lowest active extra slot owns audio. The controller stops the previous
owner before assigning audio to a replacement. Runtime evidence covers one Intel iGPU host: add, remove,
restart and re-add, pairing that survives re-adding a slot, and two simultaneous
1080p60 streams. On an Intel iGPU plus AMD dGPU host, the dGPU role, `display gpu`
moves, the temporary carry over `restart` and `display default` were exercised
at the service and listener level; a client stream encoded on the dGPU was not.
Frame rate, latency, driving the real client pointer across both windows and
per-stream audio are unverified. A controller older than this release does not know the
`displays` field and will not stop extra displays.

## Exit status and evidence

Successful commands return zero for their documented checks. Invalid CLI input
returns 2. Other failures return nonzero, including underlying operation failures;
there is no single exhaustive public numeric error taxonomy yet.

`session-check` returns 0 for clear known prerequisites, 1 for a detected conflict,
or 2 for unavailable/incomplete/failed prerequisite state. Unavailable state takes
precedence if both conditions occur. It activates no TTY or service.

Legacy `confirm-gpu`/`gpu-assert` diagnostics do not use the managed Sunshine
manifest. Missing journals/descriptors are inconclusive. Runtime acceptance must
observe the selected service identity, device policy, actual video/encoder/input
and recovery. See [installation and recovery](docs/INSTALLATION.md).
