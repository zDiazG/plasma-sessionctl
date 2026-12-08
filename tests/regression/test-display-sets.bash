set -euo pipefail
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

TEST_HOME="$(mktemp -d)"
trap 'rm -rf -- "${TEST_HOME}"' EXIT
CONFIG_DIR="${TEST_HOME}/config" REAL_HOME="${TEST_HOME}"
mkdir -p "${CONFIG_DIR}"
PLASMACTL_DISPLAY_SETS_FILE="${TEST_HOME}/sets.json"
PLASMACTL_DISPLAY_SET_LAST_FILE="${TEST_HOME}/state/last"
source "${BASH_SOURCE[0]%/*}/../../libexec/plasmactl-display-sets"
cat >"${PLASMACTL_DISPLAY_SETS_FILE}" <<'JSON'
[
  {"id":"desk","title":"Desk","displays":["main","1","2"],"gpu":"igpu","plasma_gpu":"dgpu","gpus":{"2":"dgpu","3":"auto"}},
  {"id":"tv","title":"Television","displays":["main","4"]},
  {"id":"Desk","title":"Collision","displays":["main"]}
]
JSON

ok() { _display_sets_normalize_cli "$@" || fail "rejected: $*"; }
bad() { if _display_sets_normalize_cli "$@" >/dev/null 2>&1; then fail "accepted invalid: $*"; fi; }
expect_args() { [[ "${DISPLAY_SET_NORMALIZED_ARGS[*]}" == "$1" ]] || fail "normalized args '$*' differ: ${DISPLAY_SET_NORMALIZED_ARGS[*]}"; }

ok profile Television start
expect_args start
[[ "$PLASMACTL_DISPLAY_SET_ID" == tv && "$PLASMACTL_PROFILE_FULL_SELECTION" == true ]] || fail 'explicit profile metadata missing'
ok profile desk restart
expect_args restart
[[ "$PLASMACTL_ACTIVATION_GPU" == igpu && "$PLASMACTL_ACTIVATION_GPUS_JSON" == '{"2":"dgpu"}' ]] || fail 'profile GPU defaults/auto inheritance differ'
[[ "$PLASMACTL_ACTIVATION_PLASMA_GPU" == dgpu ]] || fail 'profile KWin GPU default was not resolved'
ok profile desk graphics auto
[[ "${DISPLAY_SET_NORMALIZED_ARGS[*]}" == 'profile desk graphics auto' && "${PLASMACTL_PROFILE_GRAPHICS_UPDATE}" == auto ]] || fail 'profile graphics setter grammar differs'
ok main start --verbose
[[ "${DISPLAY_SET_NORMALIZED_ARGS[*]}" == 'start --verbose' && "$PLASMACTL_ACTIVATION_TARGETED" == true && "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["main"]' ]] || fail 'main selector normalization differs'
ok display 3 stop
expect_args stop
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["3"]' ]] || fail 'targeted stop differs'
ok profile desk start
expect_args start
PLASMACTL_AUTOBOOT_START=false
ok autostart --profile desk
expect_args start
[[ "${PLASMACTL_AUTOBOOT_START}" == true && "${PLASMACTL_DISPLAY_SET_ID}" == desk ]] || fail 'autostart did not preserve profile selection or boot marker'
ok profile desk start
[[ "${PLASMACTL_AUTOBOOT_START}" == false ]] || fail 'normal start inherited the boot-hook marker'
ok restart desk
expect_args restart
ok start --profile desk --verbose
[[ "${DISPLAY_SET_NORMALIZED_ARGS[*]}" == 'start --verbose' ]] || fail 'flag reordering swallowed option'
ok --profile desk start
expect_args start
_display_sets_record_success || fail 'last-used profile write failed'
ok start
expect_args start
[[ "$PLASMACTL_DISPLAY_SET_ID" == desk ]] || fail 'last profile not selected on bare start'
ok autostart
expect_args start
[[ "${PLASMACTL_AUTOBOOT_START}" == true && "${PLASMACTL_DISPLAY_SET_ID}" == desk && "${PLASMACTL_ACTIVATION_PLASMA_GPU}" == dgpu ]] || fail 'autostart did not resolve the last-used profile and compositor GPU'
ok restart
[[ "$PLASMACTL_DISPLAY_SET_ID" == desk ]] || fail 'last profile not selected on bare restart'
ok
expect_args start
[[ "$PLASMACTL_DISPLAY_SET_ID" == desk ]] || fail 'bare invocation did not select last profile'

ok --verbose main
expect_args 'start --verbose'
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["main"]' ]] || fail 'bare main selected the last profile'
ok stop display 3
expect_args stop
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["3"]' ]] || fail 'verb-first display stop differs'
ok profile tv
expect_args start
ok --profile=tv
expect_args start
ok --verbose start display add 3, 4
expect_args 'start --verbose'
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["main","1","2","3","4"]' ]] || fail 'inline clause lost the last profile'
ok restart desk display add 3:igpu, 4 display remove 2 --verbose
expect_args 'restart --verbose'
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["main","1","3","4"]' && "$(jq -r '."3"' <<<"$PLASMACTL_ACTIVATION_GPUS_JSON")" == igpu ]] || fail 'combined display clauses lost selection or role'
ok start display remove 2 --profile desk
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["main","1"]' ]] || fail 'inline remove lost the selected profile'

ok profile desk start add 1, 2 3 --verbose
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["main","1","2","3"]' ]] || fail 'space/comma add selection differs'
[[ "$PLASMACTL_ACTIVATION_GPUS_JSON" == '{"2":"dgpu"}' ]] || fail 'auto override should inherit and profile default preserved'
ok start --profile desk --add-display 3,4 --remove-display 1
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["main","2","3","4"]' ]] || fail 'inline add/remove set differs'
ok start --profile desk --add-display 3,4 2:dgpu
[[ "$(jq -r '. ["2"]' <<<"$PLASMACTL_ACTIVATION_GPUS_JSON")" == dgpu ]] || fail 'scoped GPU role missing'
ok start --profile desk --add-display 4 --verbose
[[ "${DISPLAY_SET_NORMALIZED_ARGS[*]}" == 'start --verbose' ]] || fail 'display clause remained positional'
ok start --profile desk --remove-display 1,2
[[ "$PLASMACTL_ACTIVATION_DISPLAYS_JSON" == '["main"]' ]] || fail 'remove unexpectedly discarded baseline main'

# `display add/list/gpu/default/remove/firewall` remain legacy command syntax.
for legacy in 'display add 1' 'display list' 'display gpu 1 igpu' 'display default dgpu' 'display remove 1' 'display firewall'; do
    read -r -a argv <<<"$legacy"
    ok "${argv[@]}"
    [[ "${DISPLAY_SET_NORMALIZED_ARGS[*]}" == "$legacy" ]] || fail "legacy command was rewritten: $legacy"
done

bad profile desk stop --add-display 2
bad profile desk stop --gpu dgpu
bad start --profile desk --profile tv
bad profile Television start --profile desk
bad start --profile=
bad start --add-display
bad start --add-display 9
bad start --remove-display 1:dgpu
bad main launch
bad profile desk gpu bad
bad profile desk gpu igpu extra
bad profile desk graphics bad
bad profile desk graphics dgpu extra
bad profile missing start
bad profile Desk start

# Profile GPU setter normalizes to an ID so titles cannot alter lookup later.
ok profile Television gpu dgpu
[[ "${DISPLAY_SET_NORMALIZED_ARGS[*]}" == 'profile tv gpu dgpu' && "$PLASMACTL_PROFILE_GPU_UPDATE" == dgpu ]] || fail 'profile GPU setter grammar differs'

printf '{bad json\n' >"${PLASMACTL_DISPLAY_SETS_FILE}"
bad start --profile desk
printf '[{"id":"bad\nkey","title":"Bad","displays":["main"]}]\n' >"${PLASMACTL_DISPLAY_SETS_FILE}"
bad start --profile bad
printf '[{"id":"empty","title":"Empty","displays":[]}]\n' >"${PLASMACTL_DISPLAY_SETS_FILE}"
bad profile empty start

printf '[{"id":"persist","title":"Persist","displays":["main"]}]\n' >"${PLASMACTL_DISPLAY_SETS_FILE}"
_display_sets_lookup persist || fail 'persist profile lookup failed'
display_set_record_success || fail 'last-used write failed'
[[ "$(cat "$PLASMACTL_DISPLAY_SET_LAST_FILE")" == persist ]] || fail 'last-used ID differs'
[[ ! -e "${PLASMACTL_DISPLAY_SET_LAST_FILE}.missing" ]] || fail 'unexpected state file'
printf 'PASS: display set parsing and storage\n'
