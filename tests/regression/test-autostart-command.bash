set -euo pipefail
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

fixture_source="${TEST_HOME}/plasmactl-autostart-functions"
sed -e '/^case "${1:-}" in$/,$d' \
    -e "s|^PLASMACTL_ROOT=.*|PLASMACTL_ROOT=\"${PLASMACTL_REPO_ROOT}\"|" \
    "${PLASMACTL_REPO_ROOT}/plasmactl" >"${fixture_source}"
source "${fixture_source}" --help

PLASMA_SESSION_BACKEND=systemd-scope
TTY_NAME=tty2
SESSION=plasma
REAL_HOME="${TEST_HOME}"
TMUX_BIN=/usr/bin/tmux
SCOPE_STATE_FILE="${TEST_HOME}/scope-state.json"
PLASMACTL_DISPLAY_SET_ID=desk
LOCK_FILE="${TEST_HOME}/controller.lock"
fixture_tty=/dev/tty2
fixture_tmux=false
dispatch_count=0

tty() { printf '%s\n' "${fixture_tty}"; }
check_tty_session() { return 0; }
get_tty_session_id() { printf '2\n'; }
_scope_validate_login() { [[ "$1" == 2 ]]; }
check_tty_seat0() { return 0; }
check_tmux_session() { [[ "${fixture_tmux}" == true ]]; }
_run_as_user() {
    [[ "$*" == "/usr/bin/tmux new-session -d -s plasma -c ${REAL_HOME}" ]] || fail "unexpected tmux creation: $*"
    fixture_tmux=true
}
_scope_stale_boot() { return 1; }
_scope_load() { return 0; }
_scope_status() { return 0; }
unset PLASMACTL_LOCK_FD
acquire_lock || fail 'initial lifecycle lock acquisition failed'
lock_fd="${PLASMACTL_LOCK_FD}"
acquire_lock || fail 'nested lifecycle lock acquisition failed'
[[ "${PLASMACTL_LOCK_FD}" == "${lock_fd}" ]] || fail 'nested lifecycle acquisition replaced the held lock'
release_lock
unset -f acquire_lock
acquire_lock() { return 0; }
_cmd_activation_dispatch() {
    [[ "$1" == start ]] || fail "unexpected lifecycle action: $*"
    ((dispatch_count += 1))
}

cmd_autostart || fail 'autostart failed for configured local TTY'
[[ "${fixture_tmux}" == true && "${dispatch_count}" == 1 ]] || fail 'autostart did not establish tmux and start once'

printf '{"current":"run"}\n' >"${SCOPE_STATE_FILE}"
cmd_autostart || fail 'autostart failed with a healthy current execution'
[[ "${dispatch_count}" == 1 && -f "${SCOPE_STATE_FILE}" ]] || fail 'healthy execution was restarted or altered'

fixture_tty=/dev/pts/4
if cmd_autostart >/dev/null 2>&1; then fail 'autostart accepted a non-configured TTY'; fi
[[ "${dispatch_count}" == 1 ]] || fail 'wrong TTY reached lifecycle dispatch'

fixture_tty=/dev/tty2
_scope_status() { return 1; }
if cmd_autostart >/dev/null 2>&1; then fail 'autostart replaced an unhealthy current execution'; fi
[[ "${dispatch_count}" == 1 && -f "${SCOPE_STATE_FILE}" ]] || fail 'unhealthy current execution was altered'

_scope_stale_boot() { return 0; }
_scope_status() { return 0; }
cmd_autostart || fail 'autostart failed to recover a validated prior-boot record'
[[ "${dispatch_count}" == 2 && ! -e "${SCOPE_STATE_FILE}" ]] || fail 'prior-boot record was not removed before starting'

printf 'PASS: autostart TTY guard, idempotence, and unsafe-state preservation\n'
