set -euo pipefail
fail() { echo "FAIL: $*" >&2; exit 1; }
LOGINCTL_BIN=false
ACTIVATE_TTY_ON_START=true
TTY_NAME=tty2
CHVT_BIN=/usr/bin/chvt
fixture_active=no
get_session_active_state() { echo "$fixture_active"; }
_scope_validate_login() { [[ "$1" == 2 ]]; }
_sudo() { [[ "$*" == '/usr/bin/chvt 2' ]] || return 1; fixture_active=yes; }
_scope_activate_login 2 || fail 'restricted fallback failed'
[[ "$fixture_active" == yes ]] || fail 'fallback did not activate configured TTY'
fixture_active=no
if _scope_activate_login 999; then fail 'foreign session reached fallback'; fi
[[ "$fixture_active" == no ]] || fail 'foreign session switched VT'

SCOPE_STATE_FILE="$(mktemp)"
printf '{"stale":true}\n' >"${SCOPE_STATE_FILE}"
_scope_stale_boot() { return 0; }
_scope_start_transaction() { [[ ! -e "${SCOPE_STATE_FILE}" ]]; }
_scope_start || fail 'start did not discard validated prior-boot state before transaction'
[[ ! -e "${SCOPE_STATE_FILE}" ]] || fail 'prior-boot scope state remained after start recovery'
_scope_stale_boot() { return 1; }
printf '{"current-or-invalid":true}\n' >"${SCOPE_STATE_FILE}"
_scope_start && fail 'start discarded a state record that was not proven stale'
[[ -f "${SCOPE_STATE_FILE}" ]] || fail 'unverified scope state was removed'
rm -f -- "${SCOPE_STATE_FILE}"
printf 'PASS: restricted activation fallback and session validation\n'
