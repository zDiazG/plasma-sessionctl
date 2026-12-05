set -euo pipefail
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

PLASMACTL_ACTIVATION_DISPLAYS_JSON='["1","2"]'
PLASMACTL_ACTIVATION_GPUS_JSON='{"1":"igpu","2":"dgpu"}'
PLASMACTL_ACTIVATION_GPU=
PLASMACTL_ACTIVATION_TARGETED=false
PLASMACTL_DISPLAY_SET_ID=desk
PLASMACTL_DISPLAY_SET_LAST_FILE="${TEST_HOME}/last-used"
PLASMA_SESSION_BACKEND=systemd-scope
PLASMA_ONLY=false
DISPLAY_RESOLUTION=1920x1080
SCOPE_STATE_FILE="${TEST_HOME}/scope-state.json"

fixture_source="${TEST_HOME}/plasmactl-functions"
sed -e '/^case "${1:-}" in$/,$d' -e "s|^PLASMACTL_ROOT=.*|PLASMACTL_ROOT=\"${PLASMACTL_REPO_ROOT}\"|" "${PLASMACTL_REPO_ROOT}/plasmactl" >"${fixture_source}"
source "${fixture_source}" --help
PLASMA_SESSION_BACKEND=systemd-scope
PLASMA_ONLY=false
PLASMACTL_ACTIVATION_DISPLAYS_JSON='["1","2"]'
PLASMACTL_ACTIVATION_GPUS_JSON='{"1":"igpu","2":"dgpu"}'
PLASMACTL_DISPLAY_SET_ID=desk
PLASMACTL_DISPLAY_SET_LAST_FILE="${TEST_HOME}/last-used"
DISPLAY_RESOLUTION=1920x1080
SCOPE_STATE_FILE="${TEST_HOME}/scope-state.json"
acquire_lock() { :; }
_display_gpu_role() { printf 'igpu\n'; }
_sunshine_resolve_role() { printf '%s\n' "${1:-auto}"; }
_scope_sunshine_helper() { [[ "$*" == check* ]]; }
_scope_load() { return 0; }
_activation_stream_present() { return 1; }
_activation_stream_stop() { return 0; }
_scope_start() { printf 'start\n' >>"${TEST_HOME}/calls"; printf '{"displays":{}}\n' >"${SCOPE_STATE_FILE}"; }
_scope_stream_action() { printf '%s %s\n' "$1" "$2" >>"${TEST_HOME}/calls"; }
cmd_start() { return 99; }
display_set_record_success() { printf '%s\n' "${PLASMACTL_DISPLAY_SET_ID}" >"${PLASMACTL_DISPLAY_SET_LAST_FILE}"; }
_scope_stop() { printf 'stop\n' >>"${TEST_HOME}/calls"; }
err() { printf '%s\n' "$*" >>"${TEST_HOME}/errors"; }

: >"${TEST_HOME}/calls"
rm -f "${SCOPE_STATE_FILE}" "${PLASMACTL_DISPLAY_SET_LAST_FILE}"
_cmd_activation_dispatch start || fail 'fresh selected start failed'
mapfile -t calls <"${TEST_HOME}/calls"
[[ "${calls[0]}" == start && "${calls[1]}" == 'slot-add {"index":"1","resolution":"1920x1080","gpu_role":"igpu"}' && "${calls[2]}" == 'slot-add {"index":"2","resolution":"1920x1080","gpu_role":"dgpu"}' ]] || fail "fresh start calls differ: ${calls[*]:-none}"
[[ "$(cat "${PLASMACTL_DISPLAY_SET_LAST_FILE}")" == desk ]] || fail 'successful full start did not record profile'

: >"${TEST_HOME}/calls"
_activation_stream_present() { [[ "$1" == main || "$1" == 2 ]]; }
_cmd_activation_dispatch stop || fail 'targeted stop failed'
mapfile -t calls <"${TEST_HOME}/calls"
[[ "${#calls[@]}" == 0 ]] || fail "targeted stop unexpectedly changed managed execution: ${calls[*]}"
_activation_stream_stop() { printf '%s\n' "$1" >>"${TEST_HOME}/calls"; }
PLASMACTL_ACTIVATION_DISPLAYS_JSON='["main","2"]'
_cmd_activation_dispatch stop || fail 'targeted main/slot stop failed'
mapfile -t calls <"${TEST_HOME}/calls"
[[ "${calls[*]}" == 'main 2' ]] || fail "targeted main/slot stop calls differ: ${calls[*]:-none}"

PLASMACTL_ACTIVATION_DISPLAYS_JSON='["main"]'
PLASMACTL_PROFILE_FULL_SELECTION=true
_activation_stream_present() { return 0; }
_scope_load() { printf '{"displays":{"1":{"resolution":"1280x720"}}}\n' >"${SCOPE_STATE_FILE}"; }
_cmd_activation_dispatch restart || fail 'full profile restart failed'
grep -Fxq stop "${TEST_HOME}/calls" || fail 'full restart did not stop the existing managed execution'
[[ "$(tail -n1 "${PLASMACTL_DISPLAY_SET_LAST_FILE}")" == desk ]] || fail 'successful restart did not record profile'

_activation_stream_present() { return 1; }
_scope_stream_action() { return 1; }
PLASMACTL_ACTIVATION_DISPLAYS_JSON='["1"]'
rm -f "${PLASMACTL_DISPLAY_SET_LAST_FILE}"
if _cmd_activation_dispatch start; then fail 'failed stream start reported success'; fi
[[ ! -e "${PLASMACTL_DISPLAY_SET_LAST_FILE}" ]] || fail 'failed start wrote last-used profile'

printf 'PASS: display set activation dispatch\n'
