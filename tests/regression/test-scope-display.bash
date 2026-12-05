set -euo pipefail
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
log() { :; }
err() { printf '%s\n' "$*" >> "${TEST_HOME}/errors"; }
: > "${TEST_HOME}/errors"

tmp="${TEST_HOME}/display"
mkdir -p "${tmp}/config"
SUNSHINE_CONFIG_DIR="${tmp}/config"
SCOPE_STATE_FILE="${tmp}/state.json"
REAL_UID=1234
DISPLAY_PORT_BASE=47989
WAIT_DISPLAY_OUTPUT=1
WAIT_SUNSHINE_PORTS=1
WAIT_STOP=1
run=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
primary_inv=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

# Pure derivation: ports follow the upstream offsets from the configured base.
_display_valid_index 1 && _display_valid_index 3 || fail 'valid index rejected'
_display_valid_index 4 || fail 'display 4 rejected'
! _display_valid_index 0 && ! _display_valid_index 5 && ! _display_valid_index x || fail 'bad index accepted'
DISPLAY_GPU_FILE="${tmp}/display-gpu.json"
[[ "$(_display_gpu_role 1)" == dgpu && "$(_display_gpu_role 2)" == dgpu && "$(_display_gpu_role 3)" == dgpu && "$(_display_gpu_role 4)" == dgpu ]] ||
    fail 'configured display GPU defaults differ'
[[ "$(_display_gpu_source 1)" == 'dgpu config' ]] || fail 'display 1 role source not reported'
# The scenarios below were written for an iGPU display 1; the role cases set it explicitly.
DISPLAY1_GPU=igpu
SUNSHINE_GPU_POLICY="${tmp}/gpu-policy.json"
jq -n --arg u "${REAL_UID}" '{schema:1,users:{($u):{gpus:{igpu:"0000:00:02.0",dgpu:"0000:03:00.0"}}}}' > "${SUNSHINE_GPU_POLICY}"
SUNSHINE_GPU_DEFAULT=auto
[[ "$(_sunshine_resolve_role)" == dgpu ]] || fail 'automatic Sunshine role did not prefer the dGPU'
[[ "$(_sunshine_resolve_role igpu)" == igpu ]] || fail 'explicit Sunshine role was overridden'
_display_valid_resolution 1920x1080 && _display_valid_resolution 1366x768 || fail 'valid resolution rejected'
for bad in 1920 axb 100x100 99999x1080 1920x1080x2 '1920x1080;id'; do
    ! _display_valid_resolution "${bad}" || fail "resolution accepted: ${bad}"
done
[[ "$(_display_port 1)" == 48989 && "$(_display_port 3)" == 50989 && "$(_display_port 4)" == 51989 ]] || fail 'port base not derived'
[[ "$(_display_tcp_ports 4)" == '51984 51989 51990 52010' && "$(_display_udp_ports 4)" == '51998 51999 52000' ]] || fail 'display 4 port set differs'
[[ "$(_display_tcp_ports 1)" == '48984 48989 48990 49010' ]] || fail 'TCP port set differs'
[[ "$(_display_udp_ports 1)" == '48998 48999 49000' ]] || fail 'UDP port set differs'
[[ "$(_display_sunshine_run "${run}" 2)" == "${run}-s2" ]] || fail 'stream run suffix differs'
[[ "$(_display_unit "${run}" 2)" == "plasmactl-display-${run}-2.service" ]] || fail 'output unit name differs'
fw="$(_display_print_firewall 1)"
grep -Fq 'port 48984,48989,48990,49010 proto tcp' <<< "${fw}" || fail 'firewall TCP line missing'
grep -Fq 'port 48998,48999,49000 proto udp' <<< "${fw}" || fail 'firewall UDP line missing'
grep -Fq '<client-network>' <<< "${fw}" || fail 'firewall text must not assume a network'

# Profile generation publishes absent files only and never rewrites operator edits.
_display_prepare_config 1 /dev/dri/by-path/pci-0000:00:02.0-render || fail 'profile not published'
conf="$(_display_config 1)"
for expected in 'port = 48989' 'stream_audio = disabled' 'capture = kwin' 'output_name = Virtual-plasmactl-d1' \
    'wan_encryption_mode = 2' 'lan_encryption_mode = 1' 'controller = disabled' 'origin_web_ui_allowed = lan' \
    "log_path = ${SUNSHINE_CONFIG_DIR}/sunshine-display1.log" 'file_state = sunshine_state_display1.json' 'adapter_name = /dev/dri/by-path/pci-0000:00:02.0-render'; do
    grep -Fxq "${expected}" "${conf}" || fail "generated profile lacks: ${expected}"
done
# The LAN origin is appended when the host has a route, so match the loopback prefix.
grep -Fq 'csrf_allowed_origins = https://localhost:48990,https://127.0.0.1:48990' "${conf}" || fail 'display 1 web UI origin not allowed'
grep -Eq '^sunshine_name = .+-display1$' "${conf}" || fail 'generated name lacks the display suffix'
! grep -Eq '47989$' "${conf}" || fail 'display profile reuses the primary port'
jq -e '.apps[0].name == "Desktop"' "$(_display_apps 1)" >/dev/null || fail 'apps list not published'
[[ -z "$(find "${SUNSHINE_CONFIG_DIR}" -maxdepth 1 -name '.plasmactl-display.*')" ]] || fail 'staging directory left behind'
printf 'operator config\n' > "${conf}"
_display_prepare_config 1 /dev/dri/by-path/pci-0000:00:02.0-render || fail 'existing profile must be accepted'
[[ "$(cat "${conf}")" == 'operator config' ]] || fail 'operator profile was overwritten'
rm -- "${conf}"; ln -s /etc/passwd "${conf}"
! _display_prepare_config 1 /dev/dri/by-path/pci-0000:00:02.0-render || fail 'symlinked profile accepted'
rm -- "${conf}"

# Layout: real outputs anchor at the origin, extras follow in slot order.
bad='{"outputs":[{"name":"Virtual-plasmactl-d1","enabled":null,"pos":{"x":0,"y":0},"size":{"width":1920,"height":1080},"scale":1},{"name":"HDMI-A-1","enabled":true,"pos":{"x":1920,"y":0},"size":{"width":1920,"height":1080},"scale":1}]}'
[[ "$(_display_layout_args <<< "${bad}" | tr '\n' ' ')" == 'output.HDMI-A-1.position.0,0 output.Virtual-plasmactl-d1.position.1920,0 ' ]] || fail 'swapped layout not corrected'
scaled='{"outputs":[{"name":"DP-1","enabled":true,"pos":{"x":0,"y":0},"size":{"width":3840,"height":2160},"scale":2},{"name":"Virtual-plasmactl-d2","pos":{"x":0,"y":0},"size":{"width":1280,"height":720},"scale":1},{"name":"Virtual-plasmactl-d1","pos":{"x":9,"y":9},"size":{"width":1920,"height":1080},"scale":1}]}'
[[ "$(_display_layout_args <<< "${scaled}" | tr '\n' ' ')" == 'output.DP-1.position.0,0 output.Virtual-plasmactl-d1.position.1920,0 output.Virtual-plasmactl-d2.position.3840,0 ' ]] || fail 'scaled multi-slot layout wrong'
[[ -z "$(_display_layout_args <<< '{"outputs":[{"name":"Virtual-plasmactl-d1","pos":{"x":0,"y":0},"size":{"width":10,"height":10},"scale":1}]}')" ]] || fail 'layout without a real output must do nothing'

# Taskbar: the panel script targets the output by geometry, removes before the
# output goes, and refuses malformed geometry without evaluating anything.
_display_user_env() { printf '%s\n' "$*" >> "${TEST_HOME}/plasma-calls"; }
: > "${TEST_HOME}/plasma-calls"
_display_panel_eval remove '1920 0 1920 1080' >/dev/null || fail 'remove evaluation failed'
grep -Fq 'p.remove()' "${TEST_HOME}/plasma-calls" || fail 'remove does not delete the panel'
grep -Fq 'X=1920,Y=0,W=1920,H=1080' "${TEST_HOME}/plasma-calls" || fail 'geometry not passed to the script'
grep -Fq "action === 'remove'" "${TEST_HOME}/plasma-calls" || fail 'remove branch missing'
: > "${TEST_HOME}/plasma-calls"
_display_panel_eval add '1920 0 1920 1080' >/dev/null || fail 'add evaluation failed'
grep -Fq 'new Panel' "${TEST_HOME}/plasma-calls" || fail 'add does not create a panel'
grep -Fq "location = 'bottom'" "${TEST_HOME}/plasma-calls" || fail 'panel is not at the bottom'
: > "${TEST_HOME}/plasma-calls"
_display_panel_eval check '1920 0 1920 1080' >/dev/null || fail 'check evaluation failed'
grep -Fq "action === 'check'" "${TEST_HOME}/plasma-calls" || fail 'check action missing'
: > "${TEST_HOME}/plasma-calls"
! _display_panel_eval add '1920; id 0 1920 1080' >/dev/null 2>&1 || fail 'malformed geometry accepted'
[[ ! -s "${TEST_HOME}/plasma-calls" ]] || fail 'malformed geometry reached plasmashell'

# --- stateful fixture -------------------------------------------------------
out_file="${tmp}/out.state"; calls="${tmp}/calls"
sun_state() { printf '%s/sun-%s.state\n' "${tmp}" "${1##*-}"; }
reset_fixture() {
    jq -n --arg run "${run}" --arg inv "${primary_inv}" \
        '{schema:1,phase:"running",run:$run,sid:"2",wayland:"wayland-1",gpu:"/dev/dri/card1",
          sunshine:{role:"igpu",profile:"performance",display:"wayland-1",audio_enabled:true,invocation:$inv}}' > "${SCOPE_STATE_FILE}"
    SUNSHINE_PERF_CONFIG="${tmp}/primary.conf"
    SUNSHINE_PROFILE=performance
    printf 'min_log_level = info\ncapture = kwin\noutput_name = HDMI-A-1\n' > "${SUNSHINE_PERF_CONFIG}"
    printf 'inactive\n\n' > "${out_file}"
    rm -f -- "${tmp}"/sun-*.state
    : > "${calls}"
    fixture_listen=false; fixture_output=true; fixture_taskbar=0; fixture_helper_start=ok; fixture_krfb=ok; fixture_query=present; fixture_swap=false; fixture_helper_count=0
    DISPLAY1_GPU=igpu; DISPLAY2_GPU=igpu
    rm -f -- "${DISPLAY_GPU_FILE}"; DISPLAY_GPU_TEMPORARY=false; DISPLAY1_GPU=igpu
}
eval "$(declare -f _scope_load | sed '1s/^_scope_load/_real_scope_load/')"
_scope_load() { return 0; }
_scope_stale_boot() { return 1; }
acquire_lock() { return 0; }
_tcp_port_listening() { [[ "${fixture_listen}" == true ]]; }
_udp_port_listening() { return 1; }
_display_adapter() { printf '/dev/dri/by-path/pci-0000:00:02.0-render\n'; }
_display_adapter_for_role() {
    if [[ "$1" == dgpu ]]; then printf '/dev/dri/by-path/pci-0000:03:00.0-render\n'; else printf '/dev/dri/by-path/pci-0000:00:02.0-render\n'; fi
}
command() { [[ "$1" == -v ]] && return 0; builtin command "$@"; }
_display_arrange() { printf 'arrange %s\n' "$1" >> "${calls}"; }
_display_remove_orphan_panels() { :; }
_display_taskbar() {
    printf 'taskbar %s %s %s\n' "$1" "$2" "$3" >> "${calls}"
    [[ "${fixture_swap:-false}" != true ]] || printf 'active\nabababababababababababababababab\n' > "${out_file}"
    return "${fixture_taskbar:-0}"
}
_display_output_present() { [[ "${fixture_output}" == true ]]; }
_display_output_query_state() {
    [[ "${fixture_query:-present}" != fail ]] || return 2
    [[ "${fixture_query:-present}" == present ]] && return 0
    return 1
}
_display_user_env() {
    printf 'systemd-run %s\n' "$*" >> "${calls}"
    [[ "${fixture_krfb}" == ok ]] || return 1
    printf 'active\ncccccccccccccccccccccccccccccccc\n' > "${out_file}"
}
_scope_unit() {
    if [[ "$1" == plasmactl-display-* ]]; then
        printf 'LoadState=loaded\nActiveState=%s\nInvocationID=%s\nMainPID=7\n' "$(sed -n 1p "${out_file}")" "$(sed -n 2p "${out_file}")"
    else
        printf 'LoadState=loaded\nActiveState=active\nInvocationID=%s\nMainPID=8\n' "${primary_inv}"
    fi
}
_scope_systemctl() {
    printf 'systemctl %s\n' "$*" >> "${calls}"
    [[ "$1" == stop ]] || fail "unexpected manager call: $*"
    printf 'inactive\n\n' > "${out_file}"
}
_scope_sunshine_helper() {
    printf 'helper %s\n' "$*" >> "${calls}"
    local action="$1" srun="$2" role="${3:-igpu}"
    if [[ "${srun}" == "${run}" ]]; then
        printf '{"unit":"plasmactl-sunshine-u1234-%s@%s.service","state":"active","invocation":"%s","recorded":true,"listeners":[47990,48010]}\n' "${role}" "${run}" "${primary_inv}"
        return 0
    fi
    local sun_file; sun_file="$(sun_state "${srun}")"
    [[ -f "${sun_file}" ]] || printf '{"state":"inactive","invocation":"","recorded":false,"listeners":[]}\n' > "${sun_file}"
    case "${action}" in
        status) ;;
        start)
            [[ "${fixture_helper_start}" != fail ]] || { printf '{"unit":"x","state":"failed","invocation":"dddddddddddddddddddddddddddddddd","recorded":true,"listeners":[]}\n' > "${sun_file}"; return 1; }
            local base=$(( 47989 + 1000 * ${srun##*-s} ))
            (( fixture_helper_count += 1 ))
            local fixture_inv=dddddddddddddddddddddddddddddddd
            (( fixture_helper_count == 1 )) || fixture_inv=eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            (( fixture_helper_count < 3 )) || fixture_inv=ffffffffffffffffffffffffffffffff
            printf '{"state":"active","invocation":"%s","recorded":true,"listeners":[%s,%s]}\n' "${fixture_inv}" $(( base + 1 )) $(( base + 21 )) > "${sun_file}" ;;
        stop) printf '{"state":"inactive","invocation":"","recorded":false,"listeners":[]}\n' > "${sun_file}" ;;
    esac
    jq -c --arg unit "plasmactl-sunshine-u1234-${role}@${srun}.service" '. + {unit:$unit}' "${sun_file}"
}
displays() { jq -c '.displays // {}' "${SCOPE_STATE_FILE}"; }

# A normal add records identities before use and ends with a ready stream.
reset_fixture
cmd_display add 1 1920x1080 > "${tmp}/add.out" || fail 'add failed'
grep -Fq -- "--name plasmactl-d1 --resolution 1920x1080" "${calls}" || fail 'virtual output was not requested with its name'
grep -Fq 'arrange wayland-1' "${calls}" || fail 'outputs were not arranged after creation'
grep -Fq 'taskbar add wayland-1 Virtual-plasmactl-d1' "${calls}" || fail 'taskbar not added for the new output'
grep -Fq "helper start ${run}-s1 igpu 2 wayland-1 display1" "${calls}" || fail 'extra Sunshine did not use the stream run and profile'
[[ "$(jq -r '.displays["1"].sunshine_invocation' "${SCOPE_STATE_FILE}")" == dddddddddddddddddddddddddddddddd ]] || fail 'Sunshine invocation not recorded'
[[ "$(jq -r '.displays["1"].output_invocation' "${SCOPE_STATE_FILE}")" == cccccccccccccccccccccccccccccccc ]] || fail 'output invocation not recorded'
[[ "$(jq -r '.displays["1"].port' "${SCOPE_STATE_FILE}")" == 48989 ]] || fail 'port not recorded'
grep -Fq 'ufw allow from <client-network>' "${tmp}/add.out" || fail 'next steps lack firewall guidance'

# A regular execution can provision independent slots with no primary stream.
# Stop and re-add replace only that slot's invocation and state.
reset_fixture
jq '.sunshine = null' "${SCOPE_STATE_FILE}" > "${tmp}/state.new" && mv -- "${tmp}/state.new" "${SCOPE_STATE_FILE}"
PLASMA_SESSION_BACKEND=systemd-scope
_scope_stream_action slot-add '{"index":1,"resolution":"1920x1080"}' >/dev/null || fail 'slot provisioning without main failed'
_scope_stream_action slot-add '{"index":2,"resolution":"1280x720"}' >/dev/null || { cat "${TEST_HOME}/errors" >&2; fail 'second slot provisioning without main failed'; }
[[ "$(jq -r '.displays|keys|join(",")' "${SCOPE_STATE_FILE}")" == 1,2 ]] || fail 'per-slot state was not retained'
[[ "$(jq -r '.displays["1"].sunshine_run' "${SCOPE_STATE_FILE}")" != "$(jq -r '.displays["2"].sunshine_run' "${SCOPE_STATE_FILE}")" ]] || fail 'slots share Sunshine run state'
first_slot_inv="$(jq -r '.displays["1"].sunshine_invocation' "${SCOPE_STATE_FILE}")"
_scope_stream_action slot-remove '{"index":1}' >/dev/null || fail 'slot stop without main failed'
[[ "$(jq -r '.displays|keys|join(",")' "${SCOPE_STATE_FILE}")" == 2 ]] || fail 'slot stop removed unrelated slot state'
_scope_stream_action slot-add '{"index":1,"resolution":"1920x1080"}' >/dev/null || fail 'slot re-add failed'
[[ "$(jq -r '.displays["1"].sunshine_invocation' "${SCOPE_STATE_FILE}")" != "${first_slot_inv}" ]] || fail 're-added slot reused its prior invocation record'
[[ "$(jq -r '.displays|keys|join(",")' "${SCOPE_STATE_FILE}")" == 1,2 ]] || fail 're-add duplicated per-slot state'

# The primary can start over existing virtual outputs only with a named KWin
# capture. Audio ownership moves in stop-before-start order in both directions.
reset_fixture
jq '.sunshine = null' "${SCOPE_STATE_FILE}" > "${tmp}/state.new" && mv -- "${tmp}/state.new" "${SCOPE_STATE_FILE}"
cmd_display add 1 1920x1080 >/dev/null || fail 'slot setup for main lifecycle failed'
printf 'capture = kms\noutput_name = HDMI-A-1\nstream_audio = enabled\n' > "${SUNSHINE_PERF_CONFIG}"
: > "${calls}"
_scope_wayland_display() { printf 'wayland-1\n'; }
_scope_sunshine_preflight() { return 0; }
_scope_prepare_sunshine_config() { return 0; }
! _scope_stream_action main-start '{"profile":"performance","gpu_role":"igpu"}' >/dev/null 2>&1 || fail 'main stream started with KMS capture and virtual outputs'
! grep -q '^helper start ' "${calls}" || fail 'invalid primary capture created a stream'
printf 'capture = kwin\noutput_name = HDMI-A-1\nstream_audio = enabled\n' > "${SUNSHINE_PERF_CONFIG}"
_scope_stream_action main-start '{"profile":"performance","gpu_role":"igpu"}' >/dev/null || fail 'main stream did not start over a slot'
stop_slot_line="$(grep -n "^helper stop ${run}-s1 " "${calls}" | head -n1 | cut -d: -f1)"
start_main_line="$(grep -n "^helper start ${run} igpu " "${calls}" | tail -n1 | cut -d: -f1)"
[[ -n "${stop_slot_line}" && -n "${start_main_line}" && "${stop_slot_line}" -lt "${start_main_line}" ]] || fail 'primary audio started before the slot owner stopped'
[[ "$(jq -r '.sunshine.audio_enabled' "${SCOPE_STATE_FILE}")" == true ]] || fail 'primary loaded audio mode was not recorded'
: > "${calls}"
_scope_stream_action main-stop '{}' >/dev/null || fail 'main stream did not stop independently'
stop_main_line="$(grep -n "^helper stop ${run} igpu " "${calls}" | cut -d: -f1)"
start_slot_line="$(grep -n "^helper start ${run}-s1 " "${calls}" | tail -n1 | cut -d: -f1)"
[[ -n "${stop_main_line}" && -n "${start_slot_line}" && "${stop_main_line}" -lt "${start_slot_line}" ]] || fail 'slot audio started before primary stopped'
[[ "$(jq -r '.sunshine.stopped' "${SCOPE_STATE_FILE}")" == true ]] || fail 'stopped primary record was not retained accurately'
[[ "$(jq -r '.displays["1"].audio_enabled' "${SCOPE_STATE_FILE}")" == true ]] || fail 'slot did not regain recorded audio ownership'

reset_fixture
cmd_display add 1 1920x1080 >/dev/null || fail 'primary fixture display was not restored'

listing="$(cmd_display list)"
grep -Fq 'display 1: 1920x1080 output=active Sunshine=active port=48989' <<< "${listing}" || fail 'list does not report the stream'
rules="$(cmd_display firewall)"
grep -Fq 'port 48984,48989,48990,49010 proto tcp' <<< "${rules}" || fail 'firewall command lacks recorded stream'

rules="$(DISPLAY_PORT_BASE=50989 cmd_display firewall)"
grep -Fq 'port 48984,48989,48990,49010 proto tcp' <<< "${rules}" || fail 'firewall rules followed a changed base instead of the recorded port'
DISPLAY_PORT_BASE=50989 cmd_display list >/dev/null || fail 'list used a changed base instead of the recorded port'

# Slot reuse and conflicts are refused without touching resources.
: > "${calls}"
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'duplicate index accepted'
[[ ! -s "${calls}" ]] || fail 'duplicate add touched resources'
cmd_display add > /dev/null || { cat "${TEST_HOME}/errors" >&2; fail 'automatic slot selection failed'; }
[[ "$(jq -r '.displays|keys|join(",")' "${SCOPE_STATE_FILE}")" == 1,2 ]] || fail 'automatic slot was not the lowest free one'

# A muted primary assigns audio to the lowest extra slot, then transfers it
# without overlap when a lower slot is added.
reset_fixture; DISPLAY1_GPU=dgpu; DISPLAY2_GPU=dgpu
printf 'min_log_level = info\ncapture = kwin\noutput_name = HDMI-A-1\nstream_audio = disabled\n' > "${SUNSHINE_PERF_CONFIG}"
jq '.sunshine.audio_enabled = false' "${SCOPE_STATE_FILE}" > "${SCOPE_STATE_FILE}.tmp" && mv -- "${SCOPE_STATE_FILE}.tmp" "${SCOPE_STATE_FILE}"
cmd_display add 2 1920x1080 >/dev/null || fail 'display 2 did not start with muted primary audio'
grep -Fxq 'stream_audio = enabled' "$(_display_config 2)" || fail 'first extra stream did not receive audio'
: > "${calls}"
cmd_display add 1 1920x1080 >/dev/null || fail 'lower audio-owner slot did not start'
grep -Fxq 'stream_audio = enabled' "$(_display_config 1)" || fail 'lowest slot did not receive audio'
grep -Fxq 'stream_audio = disabled' "$(_display_config 2)" || fail 'previous audio owner was not muted'
stop_line="$(grep -n '^helper stop .*s2 ' "${calls}" | cut -d: -f1)"
start_line="$(grep -n '^helper start .*s1 ' "${calls}" | cut -d: -f1)"
[[ -n "${stop_line}" && -n "${start_line}" && "${stop_line}" -lt "${start_line}" ]] || fail 'new audio owner started before the old owner stopped'
[[ "$(jq -r '.displays|keys|join(",")' "${SCOPE_STATE_FILE}")" == 1,2 ]] || fail 'audio ownership changed the display set'
: > "${calls}"
cmd_display remove 1 >/dev/null || fail 'audio owner removal failed'
grep -Fxq 'stream_audio = enabled' "$(_display_config 2)" || fail 'remaining display did not take audio after owner removal'
[[ "$(jq -r '.displays|keys|join(",")' "${SCOPE_STATE_FILE}")" == 2 ]] || fail 'audio-owner removal lost the remaining display'
stop_line="$(grep -n '^helper stop .*s2 ' "${calls}" | cut -d: -f1)"
start_line="$(grep -n '^helper start .*s2 ' "${calls}" | tail -n1 | cut -d: -f1)"
[[ -n "${stop_line}" && -n "${start_line}" && "${stop_line}" -lt "${start_line}" ]] || fail 'remaining stream did not restart after owner removal'

# A profile edit does not change the running primary until its managed session
# restarts. Refuse fallback while the loaded mode and file disagree.
reset_fixture
printf 'min_log_level = info\ncapture = kwin\noutput_name = HDMI-A-1\nstream_audio = disabled\n' > "${SUNSHINE_PERF_CONFIG}"
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'stale primary audio profile was accepted'
grep -Fq 'audio setting changed after startup' "${TEST_HOME}/errors" || fail 'stale audio refusal did not explain restart requirement'
! grep -Eq '^(systemd-run|helper start)' "${calls}" || fail 'stale audio refusal created resources'

# Removal stops Sunshine before the output and clears only its own record.
reset_fixture
cmd_display add 1 1280x720 >/dev/null
: > "${calls}"
cmd_display remove 1 || fail 'remove failed'
order="$(grep -nE '^(helper stop|systemctl stop)' "${calls}" | cut -d: -f2 | cut -d' ' -f1-2 | tr '\n' ',')"
[[ "${order}" == 'helper stop,systemctl stop,' ]] || fail "stop order was: ${order}"
[[ "$(displays)" == '{}' ]] || fail 'removed stream still recorded'
jq -e '.sunshine.invocation == "'"${primary_inv}"'"' "${SCOPE_STATE_FILE}" >/dev/null || fail 'primary record changed'

# Absolute pointer input needs a primary stream that sees every output.
reset_fixture; printf 'capture = kms\noutput_name = HDMI-A-1\n' > "${SUNSHINE_PERF_CONFIG}"
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'KMS primary capture accepted'
grep -Fq 'captures with "kms"' "${TEST_HOME}/errors" || fail 'KMS refusal does not explain the cause'
! grep -Eq '^(systemd-run|helper start|systemctl)' "${calls}" || fail 'KMS refusal created resources'
printf 'min_log_level = info\n' > "${SUNSHINE_PERF_CONFIG}"
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'primary without a capture setting accepted'
printf 'capture = kwin\n' > "${SUNSHINE_PERF_CONFIG}"
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'KWin capture without an output name accepted'
printf 'capture = kwin\noutput_name = 0\n' > "${SUNSHINE_PERF_CONFIG}"
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'numeric output index accepted for KWin capture'
printf 'capture = kms\n' > "${SUNSHINE_PERF_CONFIG}"
DISPLAY_ALLOW_PRIMARY_KMS=true cmd_display add 1 1920x1080 >/dev/null || fail 'explicit KMS override refused'
reset_fixture

# Output that KWin never reports: nothing else starts, and the record is rolled back.
reset_fixture; fixture_output=false
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'missing output accepted'
! grep -q '^helper start' "${calls}" || fail 'Sunshine started without an output'
grep -q '^systemctl stop' "${calls}" || fail 'orphaned output unit was not stopped'
[[ "$(displays)" == '{}' ]] || fail 'failed add left a record'

# Proven-absent output: cleanup proceeds without touching panels.
reset_fixture; fixture_output=false; fixture_query=absent
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'absent output accepted'
! grep -q '^taskbar remove' "${calls}" || fail 'panel removal attempted for an absent output'
grep -q '^systemctl stop' "${calls}" || fail 'absent output unit was not stopped'
[[ "$(displays)" == '{}' ]] || fail 'absent output left a record'

# Failed KScreen inspection retains the unit and its record.
reset_fixture; fixture_output=false; fixture_query=fail
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'uninspectable output accepted'
! grep -Eq '^(taskbar remove|systemctl stop|helper start)' "${calls}" || fail 'uninspectable output was modified'
[[ "$(jq -r '.displays|keys|length' "${SCOPE_STATE_FILE}")" == 1 ]] || fail 'record dropped after failed inspection'
fixture_query=absent; cmd_display remove 1 >/dev/null 2>&1 || fail 'retry after inspection failure did not clean up'
[[ "$(displays)" == '{}' ]] || fail 'retry left a record'

# systemd-run failure leaves no record and no Sunshine.
reset_fixture; fixture_krfb=fail
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'failed output start accepted'
! grep -q '^helper start' "${calls}" || fail 'Sunshine started after output failure'
[[ "$(displays)" == '{}' ]] || fail 'failed output start left a record'

# A taskbar that cannot be removed keeps its output up: stopping the output
# would orphan the panel and crash plasmashell.
reset_fixture; cmd_display add 1 1920x1080 >/dev/null; fixture_taskbar=1; : > "${calls}"
! cmd_display remove 1 >/dev/null 2>&1 || fail 'output stopped with its taskbar still present'
! grep -q '^systemctl stop' "${calls}" || fail 'output stopped after a failed taskbar removal'
[[ "$(jq -r '.displays|keys|length' "${SCOPE_STATE_FILE}")" == 1 ]] || fail 'record dropped after refused removal'
fixture_taskbar=0

# A failed Sunshine start still stops what it created: Sunshine by identity, then the output.
reset_fixture; fixture_helper_start=fail
! cmd_display add 2 1920x1080 >/dev/null 2>&1 || fail 'failed Sunshine start accepted'
grep -Fq "helper stop ${run}-s2 igpu dddddddddddddddddddddddddddddddd" "${calls}" || fail 'failed Sunshine was not stopped by identity'
grep -q '^systemctl stop' "${calls}" || fail 'output survived a failed Sunshine start'
[[ "$(displays)" == '{}' ]] || fail 'failed start left a record'

# A changed Sunshine or output invocation blocks stop and retains the record.
reset_fixture; cmd_display add 1 1920x1080 >/dev/null
printf '{"state":"active","invocation":"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","recorded":true,"listeners":[48990,49010]}\n' > "$(sun_state "${run}-s1")"
: > "${calls}"
! _scope_stop_displays >/dev/null 2>&1 || fail 'changed Sunshine invocation was stopped'
! grep -q '^helper stop' "${calls}" || fail 'helper stop issued for another invocation'
[[ "$(jq -r '.displays|keys|length' "${SCOPE_STATE_FILE}")" == 1 ]] || fail 'record dropped after refused stop'
reset_fixture; cmd_display add 1 1920x1080 >/dev/null
printf 'active\nffffffffffffffffffffffffffffffff\n' > "${out_file}"
! _scope_stop_displays >/dev/null 2>&1 || fail 'changed output invocation was stopped'
! grep -q '^systemctl stop' "${calls}" || fail 'output stopped despite a changed invocation'

! grep -q '^taskbar remove' "${calls}" || fail 'panel removed before output ownership was checked'

# An output replaced while its panel is removed is not stopped.
reset_fixture; cmd_display add 1 1920x1080 >/dev/null; fixture_swap=true; : > "${calls}"
! cmd_display remove 1 >/dev/null 2>&1 || fail 'replaced output was stopped'
! grep -q '^systemctl stop' "${calls}" || fail 'systemctl stop issued after replacement'
[[ "$(jq -r '.displays|keys|length' "${SCOPE_STATE_FILE}")" == 1 ]] || fail 'record dropped after replacement'

# list fails for a changed output invocation or a missing listener.
reset_fixture; cmd_display add 1 1920x1080 >/dev/null
cmd_display list >/dev/null || fail 'healthy list failed'
printf 'active\nffffffffffffffffffffffffffffffff\n' > "${out_file}"
! cmd_display list >/dev/null 2>&1 || fail 'list passed with a changed output invocation'
reset_fixture; cmd_display add 1 1920x1080 >/dev/null
printf '{"state":"active","invocation":"dddddddddddddddddddddddddddddddd","recorded":true,"listeners":[48990]}\n' > "$(sun_state "${run}-s1")"
! cmd_display list >/dev/null 2>&1 || fail 'list passed with a missing listener'

# Session stop tears every stream down before the primary Sunshine is touched.
reset_fixture; cmd_display add 1 1920x1080 >/dev/null; cmd_display add 2 1920x1080 >/dev/null
: > "${calls}"
_scope_stop_displays || fail 'stop of all streams failed'
[[ "$(displays)" == '{}' ]] || fail 'streams remain recorded after stop'
! grep -q "helper stop ${run} " "${calls}" || fail 'primary Sunshine stopped by the display teardown'

# Display 4 encodes on the dGPU: its Sunshine starts and stops under that role,
# its encoder is the dGPU render node, and the role is recorded for teardown.
reset_fixture; cmd_display add 4 1920x1080 >/dev/null || { cat "${TEST_HOME}/errors" >&2; fail 'display 4 add failed'; }
grep -Fq "helper start ${run}-s4 dgpu 2 wayland-1 display4" "${calls}" || fail 'display 4 did not start on the dGPU role'
grep -Fq 'adapter_name = /dev/dri/by-path/pci-0000:03:00.0-render' "$(_display_config 4)" || fail 'display 4 encoder is not the dGPU'
grep -Fq 'csrf_allowed_origins = https://localhost:51990,https://127.0.0.1:51990' "$(_display_config 4)" || fail 'display 4 web UI origin not allowed'
[[ "$(jq -r '.displays["4"].gpu_role' "${SCOPE_STATE_FILE}")" == dgpu ]] || fail 'display 4 role not recorded'
: > "${calls}"; cmd_display remove 4 >/dev/null || fail 'display 4 remove failed'
grep -Fq "helper stop ${run}-s4 dgpu" "${calls}" || fail 'display 4 stopped under the wrong role'
[[ "$(displays)" == '{}' ]] || fail 'display 4 record remained after removal'

# Persistent and temporary GPU choices: precedence, clearing, malformed file.
reset_fixture
cmd_display gpu 2 dgpu >/dev/null || fail 'persistent GPU choice refused'
[[ "$(jq -c . "${DISPLAY_GPU_FILE}")" == '{"2":"dgpu"}' ]] || fail 'persistent GPU choice not written'
[[ "$(_display_gpu_source 2)" == 'dgpu persistent' ]] || fail 'persistent choice does not win over config'
DISPLAY_GPU_TEMPORARY=true cmd_display gpu 2 igpu >/dev/null || fail 'temporary GPU choice refused'
[[ "$(jq -r '.display_gpu["2"]' "${SCOPE_STATE_FILE}")" == igpu ]] || fail 'temporary GPU choice not recorded'
[[ "$(DISPLAY_SCOPE_ACTIVE=true _display_gpu_source 2)" == 'igpu temporary' ]] || fail 'temporary choice does not win'
[[ "$(jq -c . "${DISPLAY_GPU_FILE}")" == '{"2":"dgpu"}' ]] || fail 'temporary choice changed the persistent file'
cmd_display gpu 2 dgpu >/dev/null || fail 'second persistent choice refused'
[[ "$(jq -c '.display_gpu' "${SCOPE_STATE_FILE}")" == null ]] || fail 'persistent choice left a temporary override'
! cmd_display gpu 2 amd >/dev/null 2>&1 || fail 'invalid GPU role accepted'
! cmd_display gpu 5 dgpu >/dev/null 2>&1 || fail 'invalid display slot accepted'
printf '{"2":"amd"}\n' > "${DISPLAY_GPU_FILE}"
! cmd_display gpu 3 igpu >/dev/null 2>&1 || fail 'malformed persistent file was overwritten'
[[ "$(cat "${DISPLAY_GPU_FILE}")" == '{"2":"amd"}' ]] || fail 'malformed persistent file was changed'
! _display_gpu_role 2 >/dev/null 2>&1 || fail 'malformed persistent file was ignored'

# Switching a running display restarts it: stop under the old role, start under the
# new one, and rewrite only adapter_name in its operator-owned profile.
reset_fixture; cmd_display add 2 2560x1440 >/dev/null || fail 'display 2 add failed'
printf 'qp = 99\n' >> "$(_display_config 2)"
: > "${calls}"
cmd_display gpu 2 toggle >/dev/null || { cat "${TEST_HOME}/errors" >&2; fail 'toggle of a running display failed'; }
grep -Fq "helper stop ${run}-s2 igpu" "${calls}" || fail 'toggle did not stop the old iGPU stream'
grep -Fq "helper start ${run}-s2 dgpu 2 wayland-1 display2" "${calls}" || fail 'toggle did not start on the dGPU'
[[ "$(jq -r '.displays["2"].gpu_role + " " + .displays["2"].resolution' "${SCOPE_STATE_FILE}")" == 'dgpu 2560x1440' ]] ||
    fail 'restarted display lost its role or size'
grep -Fxq 'adapter_name = /dev/dri/by-path/pci-0000:03:00.0-render' "$(_display_config 2)" || fail 'adapter not switched'
[[ "$(grep -c '^adapter_name' "$(_display_config 2)")" == 1 ]] || fail 'adapter line duplicated'
grep -Fxq 'qp = 99' "$(_display_config 2)" || fail 'operator edit lost by the adapter sync'
: > "${calls}"; cmd_display gpu 2 dgpu >/dev/null || fail 'repeat choice failed'
! grep -q '^helper st' "${calls}" || fail 'a display already on its role was restarted'

# display default: adds 1 and 2 on their roles, is idempotent, and realigns display 1.
reset_fixture; DISPLAY1_GPU=dgpu
cmd_display default >/dev/null || { cat "${TEST_HOME}/errors" >&2; fail 'display default failed'; }
[[ "$(jq -c '[.displays["1"].gpu_role, .displays["2"].gpu_role]' "${SCOPE_STATE_FILE}")" == '["dgpu","igpu"]' ]] ||
    fail 'default set did not use display 1 on dGPU and display 2 on iGPU'
grep -Fq "helper start ${run}-s1 dgpu 2 wayland-1 display1" "${calls}" || fail 'display 1 did not start on the dGPU'
: > "${calls}"; cmd_display default >/dev/null || fail 'second display default failed'
! grep -q '^helper st' "${calls}" || fail 'display default restarted displays already in place'
DISPLAY_GPU_TEMPORARY=true cmd_display default igpu >/dev/null || fail 'temporary display default failed'
[[ "$(jq -r '.displays["1"].gpu_role' "${SCOPE_STATE_FILE}")" == igpu ]] || fail 'display 1 not moved to the iGPU'
[[ "$(jq -c '.display_gpu' "${SCOPE_STATE_FILE}")" == '{"1":"igpu"}' ]] || fail 'temporary display 1 choice not recorded'
[[ ! -e "${DISPLAY_GPU_FILE}" ]] || fail 'temporary display default wrote a persistent choice'
! grep -Fq "${run}-s2" "${calls}" || fail 'display default touched display 2 while realigning display 1'

# --temporary is accepted only by the two commands that take a role.
for args in 'display gpu 1 igpu' 'display default dgpu'; do
    read -ra POSITIONAL <<< "${args}"; DISPLAY_GPU_TEMPORARY=true
    _validate_cli_arguments >/dev/null 2>&1 || fail "--temporary refused for: ${args}"
done
for args in 'display add 1' 'display gpu' 'display default' 'status'; do
    read -ra POSITIONAL <<< "${args}"; DISPLAY_GPU_TEMPORARY=true
    ! _validate_cli_arguments >/dev/null 2>&1 || fail "--temporary accepted for: ${args}"
done
DISPLAY_GPU_TEMPORARY=false
jq -e "${_DISPLAY_ROLE_MAP_OK}" <<< '{"1":"igpu","4":"dgpu"}' >/dev/null || fail 'valid restart carry rejected'
for bad in '{"5":"igpu"}' '{"1":"amd"}' '[]' '"x"'; do
    ! jq -e "${_DISPLAY_ROLE_MAP_OK}" <<< "${bad}" >/dev/null 2>&1 || fail "bad restart carry accepted: ${bad}"
done

# Preconditions: port conflict, no managed Sunshine, stopped session, bad arguments.
reset_fixture; fixture_listen=true
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'busy port accepted'
! grep -Eq '^(systemd-run|helper start|systemctl)' "${calls}" || fail 'busy-port refusal created resources'
reset_fixture; jq '.sunshine = null | .plasma_only = true' "${SCOPE_STATE_FILE}" > "${tmp}/s" && mv "${tmp}/s" "${SCOPE_STATE_FILE}"
! cmd_display add 1 1920x1080 >/dev/null 2>&1 || fail 'plasma-only execution accepted a display'
reset_fixture
rc=0; cmd_display add 7 >/dev/null 2>&1 || rc=$?; [[ "${rc}" == 2 ]] || fail 'bad index must return 2'
rc=0; cmd_display add 1 huge >/dev/null 2>&1 || rc=$?; [[ "${rc}" == 2 ]] || fail 'bad resolution must return 2'
rc=0; cmd_display bogus >/dev/null 2>&1 || rc=$?; [[ "${rc}" == 2 ]] || fail 'unknown action must return 2'
for badbase in abc 80 65000 ''; do
    rc=0; DISPLAY_PORT_BASE="${badbase}" cmd_display add 1 >/dev/null 2>&1 || rc=$?
    [[ "${rc}" == 2 ]] || fail "unsafe DISPLAY_PORT_BASE accepted: ${badbase}"
done

# The state schema accepts recorded streams and rejects malformed ones.
_scope_boot_id() { printf 'fixture-boot\n'; }
state_with() {
    jq -n --arg uid "${REAL_UID}" --arg run "${run}" --argjson d "$1" \
        '{schema:1,phase:"running",uid:$uid,boot:"fixture-boot",run:$run,scope:("plasmactl-plasma-"+$run+".scope"),
          sid:"2",tty:"tty2",gpu:"/dev/dri/card1",units:{},baseline_active:[],environment_before:{}} + (if $d == null then {} else {displays:$d} end)' > "${SCOPE_STATE_FILE}"
}
good='{"1":{"output_unit":"plasmactl-display-'"${run}"'-1.service","output_invocation":null,"sunshine_run":"'"${run}"'-s1","sunshine_invocation":null,"port":48989,"resolution":"1920x1080"}}'
state_with null; _real_scope_load || fail 'state without displays rejected'
state_with "${good}"; _real_scope_load || fail 'valid display record rejected'
jq '.display_gpu = {"1":"dgpu"}' "${SCOPE_STATE_FILE}" > "${tmp}/s" && mv "${tmp}/s" "${SCOPE_STATE_FILE}"
_real_scope_load || fail 'temporary display GPU map rejected'
jq '.display_gpu = {"1":"amd"}' "${SCOPE_STATE_FILE}" > "${tmp}/s" && mv "${tmp}/s" "${SCOPE_STATE_FILE}"
! _real_scope_load >/dev/null 2>&1 || fail 'malformed temporary display GPU map accepted'
state_with "${good}"
for mutation in '.["5"] = .["1"]' '.["1"].output_unit = "evil.service"' '.["1"].sunshine_run = "../x"' \
    '.["1"].output_invocation = "nothex"' '.["1"].resolution = "big"' '.["1"].port = "48989"'; do
    state_with "$(jq -c "${mutation}" <<< "${good}")"
    ! _real_scope_load >/dev/null 2>&1 || fail "malformed display accepted: ${mutation}"
done
