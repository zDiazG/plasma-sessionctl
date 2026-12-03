# Changelog

## Unreleased

- Document the Sunshine port map and the firewall requirement for non-default ports.
- Add `plasmactl display add|remove|list|firewall` for optional extra Moonlight displays on the scope backend: a virtual KWin output plus its own managed Sunshine instance per slot.
- Refuse `display add` while the primary profile uses KMS capture or has no output name, because KMS maps absolute mouse input over the real connectors only. `DISPLAY_ALLOW_PRIMARY_KMS=true` skips the check.
- Add a bottom taskbar to extra outputs on add and wait for its removal before stopping the output. Best effort; see the README limits.
- Re-adopt a plasmashell restarted by systemd when its process still carries the run markers, so `status`, `stop` and `restart` keep working after a shell crash.
- Re-check the extra output's taskbar after Sunshine is ready and add it again if it was lost.
- Arrange outputs on add and remove: real outputs at the origin, extra outputs to their right.
- Extend the restricted Sunshine helper with display stream instances (`<run>-s<slot>`) and fixed `display<slot>` profiles. Reinstall the integration to use them.
- Add display slot 4 and per-slot encoding GPU: `DISPLAY<N>_GPU` defaults (display 1 and 4 on the dGPU), `display gpu [<N> <igpu|dgpu|toggle>]` to persist or, with `--temporary`, apply a choice for the current activation (kept by `restart`), and a restart of the affected display. The helper accepts slot 4 and a display stream under a GPU role other than its desktop's. Reinstall the integration.
- Add `display default [igpu|dgpu]` to bring up the default display set (`DISPLAY_DEFAULT_SET`, displays 1 and 2) and realign running displays to their GPU.
- Generate `csrf_allowed_origins` for extra display profiles so their web UI accepts the LAN origin.
- Lower the `DISPLAY_PORT_BASE` ceiling to 61514 for the fourth slot.
- Check the output's invocation before removing its taskbar and again before stopping it. Clean up an output that KScreen proves absent without touching panels, and keep the record when KScreen cannot be queried.
- Keep a recorded slot's port for readiness, `display list` and `display firewall` after `DISPLAY_PORT_BASE` changes.
- Make `display list` fail when an output invocation changed or a stream's Sunshine is not ready on its recorded listeners.
- Document pairing an extra display in the installation guide.

## 0.5.1

- Recover validated execution records from previous boots without signalling current processes.
- Allow restart without an existing execution record and preserve pre-existing auxiliary services.
- Activate the configured TTY from SSH through the restricted fallback when logind requires interactive authentication.
- Align the README, CLI version banner, and source header with the release.

SSH start, stop, and restart passed on one Intel iGPU setup after reboot recovery. This does not establish recovery from every interrupted boot.

## 0.5.0

- Add an opt-in owned systemd Plasma session backend and restricted Sunshine lifecycle integration.
- Pin Intel rendering to the selected GPU and improve CLI failure handling and recovery.
- Add read-only installation planning, explicit dependency installation, versioned user CLI installation, and configuration preservation through `install.sh` and `plasmactl bootstrap`.
- Document setup, privilege boundaries, rollback, and remaining acceptance limits.

Intel wired-LAN streaming has operator acceptance. Clean-machine bootstrap, reboot acceptance, and dGPU streaming remain unverified. The legacy session backend remains the default for existing setup paths; new bootstrap configuration selects systemd-scope.
