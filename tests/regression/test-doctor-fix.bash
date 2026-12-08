set -euo pipefail

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

fixture_source="${TEST_HOME}/plasmactl-functions"
sed -e '/^case "${1:-}" in$/,$d' \
    -e "s|^PLASMACTL_ROOT=.*|PLASMACTL_ROOT=\"${PLASMACTL_REPO_ROOT}\"|" \
    "${PLASMACTL_REPO_ROOT}/plasmactl" >"${fixture_source}"
source "${fixture_source}" --help

PLASMA_SESSION_BACKEND=systemd-scope
SCOPE_STATE_FILE="${TEST_HOME}/scope-state.json"
FIX_MODE=false
declare -A unit_state=() unit_pid=()
reset_calls=()

_scope_unit() {
    local unit="$1"
    printf 'LoadState=loaded\nActiveState=%s\nMainPID=%s\n' \
        "${unit_state[${unit}]:-inactive}" "${unit_pid[${unit}]:-0}"
}
_scope_systemctl() {
    [[ "$1" == reset-failed ]] || fail "unexpected systemctl action: $*"
    local unit="$2"
    reset_calls+=("${unit}")
    unit_state[${unit}]=inactive
}
_pass() { printf 'PASS: %s\n' "$*"; }
_warn() { printf 'WARN: %s\n' "$*"; }
acquire_lock() { return 0; }

unit_state[plasma-plasmashell.service]=failed
_doctor_repair_failed_plasma_units || fail 'diagnostic-only doctor failed'
[[ "${#reset_calls[@]}" == 0 ]] || fail 'doctor reset failed unit without --fix'

FIX_MODE=true
_doctor_repair_failed_plasma_units || fail 'doctor --fix did not clear stale failed state'
[[ "${reset_calls[*]}" == plasma-plasmashell.service ]] || fail "unexpected reset calls: ${reset_calls[*]:-none}"
[[ "${unit_state[plasma-plasmashell.service]}" == inactive ]] || fail 'failed unit state was not cleared'

printf '{"previous":"boot"}\n' >"${SCOPE_STATE_FILE}"
_scope_stale_boot() { return 0; }
_doctor_clear_stale_scope_record || fail 'doctor --fix did not clear validated prior-boot state'
[[ ! -e "${SCOPE_STATE_FILE}" ]] || fail 'prior-boot scope record remained after repair'
_scope_stale_boot() { return 1; }
printf '{"unverified":"record"}\n' >"${SCOPE_STATE_FILE}"
_scope_load() { return 1; }
_doctor_clear_stale_scope_record || fail 'doctor --fix failed while preserving unverified scope state'
[[ -f "${SCOPE_STATE_FILE}" ]] || fail 'doctor removed an unverified scope record'
rm -f -- "${SCOPE_STATE_FILE}"
unset -f _scope_load

reset_calls=()
unit_state[plasma-plasmashell.service]=failed
printf '{"run":"active"}\n' >"${SCOPE_STATE_FILE}"
_doctor_repair_failed_plasma_units || fail 'doctor --fix failed while safely skipping a managed execution'
[[ "${#reset_calls[@]}" == 0 ]] || fail 'doctor reset a unit with a managed execution record'
rm -f "${SCOPE_STATE_FILE}"

unit_state[plasma-kwin_wayland.service]=active
_doctor_repair_failed_plasma_units || fail 'doctor --fix failed while safely skipping an active desktop'
[[ "${#reset_calls[@]}" == 0 ]] || fail 'doctor reset units while another desktop unit was active'
unit_state[plasma-kwin_wayland.service]=inactive

unit_state[plasma-plasmashell.service]=failed
unit_pid[plasma-plasmashell.service]=1234
_doctor_repair_failed_plasma_units || fail 'doctor --fix failed while safely skipping a live MainPID'
[[ "${#reset_calls[@]}" == 0 ]] || fail 'doctor reset a failed unit with a live MainPID'

unit_pid[plasma-plasmashell.service]=0
unit_state[plasma-plasmashell.service]=failed
REQUIRED_BINS=()
TARGET_DRM_DEVICE=/dev/null
SYSTEMCTL_BIN=doctor_fixture_systemctl
doctor_fixture_systemctl() { [[ "$*" == 'is-active --quiet getty@tty2' ]]; }
resolve_plasma_drm_device() { return 0; }
_print_drm_map() { :; }
fixture_tty_session=true
check_tty_session() { [[ "${fixture_tty_session}" == true ]]; }
get_tty_session_id() { printf '2\n'; }
check_tty_seat0() { return 0; }
check_tty_active() { return 0; }
check_tmux_session() { return 0; }
check_tmux_attached() { return 0; }
check_sunshine_ready() { return 1; }
check_sunshine_process() { return 1; }
reset_calls=()
FIX_MODE=false
doctor_status=0
cmd_doctor >"${TEST_HOME}/doctor-readonly-output" 2>&1 || doctor_status=$?
[[ "${doctor_status}" == 1 ]] || fail 'doctor did not report the failed Plasma unit'
[[ "${#reset_calls[@]}" == 0 ]] || fail 'plain doctor repaired failed unit state'
grep -Fq 'plasma-plasmashell.service failed' "${TEST_HOME}/doctor-readonly-output" ||
    fail 'doctor did not report the failed Plasma unit state'

FIX_MODE=true
doctor_status=0
cmd_doctor >"${TEST_HOME}/doctor-fix-output" 2>&1 || doctor_status=$?
[[ "${doctor_status}" == 0 ]] || fail 'doctor --fix did not clear the stale failed unit'
[[ "${reset_calls[*]}" == plasma-plasmashell.service ]] || fail 'doctor --fix did not reset exactly the failed Plasma unit'
grep -Fq 'Cleared stale failed state for plasma-plasmashell.service' "${TEST_HOME}/doctor-fix-output" ||
    fail 'doctor --fix did not report its repair'

fixture_tty_session=false
doctor_status=0
cmd_doctor >"${TEST_HOME}/doctor-no-login-output" 2>&1 || doctor_status=$?
[[ "${doctor_status}" == 1 ]] || fail 'doctor did not keep the missing login as a failed prerequisite'
grep -Fq 'cannot create a loginctl/PAM session or restart getty' "${TEST_HOME}/doctor-no-login-output" ||
    fail 'doctor did not explain why --fix cannot create a local login'
grep -Fq "journalctl -b -u getty@tty2.service" "${TEST_HOME}/doctor-no-login-output" ||
    fail 'doctor did not give the next diagnostic for a missing local login'

printf '{"gpu":"/dev/null"}\n' >"${SCOPE_STATE_FILE}"
_scope_load() { return 0; }
resolve_plasma_drm_device() { TARGET_DRM_DEVICE=/dev/zero; return 0; }
fixture_tty_session=true
doctor_status=0
cmd_doctor >"${TEST_HOME}/doctor-managed-gpu-output" 2>&1 || doctor_status=$?
[[ "${doctor_status}" == 0 ]] || fail 'doctor rejected a valid managed execution GPU'
grep -Fq 'Plasma target: /dev/null' "${TEST_HOME}/doctor-managed-gpu-output" ||
    fail 'doctor reported the configured default instead of the managed execution GPU'
rm -f -- "${SCOPE_STATE_FILE}"

printf 'PASS: doctor repairs only stale failed Plasma unit state\n'
