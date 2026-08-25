# shellcheck shell=bash
# Shared UI, flags, privileges, and helpers.

: "${SMP_DRY_RUN:=0}"
: "${SMP_ASSUME_YES:=0}"
: "${SMP_COLOR:=1}"

if [[ -t 1 ]] && [[ "$SMP_COLOR" == "1" ]]; then
  C_PRI='\033[38;5;33m'
  C_SEC='\033[38;5;208m'
  C_OK='\033[38;5;46m'
  C_WARN='\033[38;5;226m'
  C_ERR='\033[38;5;196m'
  C_INFO='\033[38;5;39m'
  C_MUTE='\033[38;5;245m'
  C_BOLD='\033[1m'
  C_NC='\033[0m'
else
  C_PRI='' C_SEC='' C_OK='' C_WARN='' C_ERR='' C_INFO='' C_MUTE='' C_BOLD='' C_NC=''
fi

log_info()  { printf '%b\n' "${C_INFO}${*}${C_NC}"; }
log_ok()    { printf '%b\n' "${C_OK}${*}${C_NC}"; }
log_warn()  { printf '%b\n' "${C_WARN}${*}${C_NC}"; }
log_err()   { printf '%b\n' "${C_ERR}${*}${C_NC}" >&2; }
log_mute()  { printf '%b\n' "${C_MUTE}${*}${C_NC}"; }

die() { log_err "$*"; exit 1; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

is_root() { [[ "${EUID:-$(id -u)}" -eq 0 ]]; }

require_root_for_write() {
  if ! is_root; then
    die "This action needs root (write to system files). Re-run with sudo."
  fi
}

confirm() {
  local prompt="${1:-Continue?}"
  if [[ "$SMP_ASSUME_YES" == "1" ]]; then
    return 0
  fi
  local reply
  printf '%b' "${C_WARN}${prompt} [y/N]: ${C_NC}"
  read -r reply
  [[ "$reply" == "y" || "$reply" == "Y" ]]
}

press_enter() {
  if [[ -t 0 ]]; then
    echo
    printf '%b' "${C_WARN}Press Enter to return...${C_NC}"
    read -r
  fi
}

# Integer clamp for progress bars (no bc).
clamp_int() {
  local n="${1:-0}" min="${2:-0}" max="${3:-100}"
  n="${n%.*}"
  [[ "$n" =~ ^-?[0-9]+$ ]] || n=0
  (( n < min )) && n=$min
  (( n > max )) && n=$max
  printf '%s' "$n"
}

bar() {
  local pct filled empty i
  pct="$(clamp_int "${1:-0}" 0 100)"
  filled=$((pct * 30 / 100))
  empty=$((30 - filled))
  printf '['
  for ((i = 0; i < filled; i++)); do printf '#'; done
  for ((i = 0; i < empty; i++)); do printf '-'; done
  printf '] %s%%' "$pct"
}

read_data_lines() {
  local file="$1"
  [[ -f "$file" ]] || die "Missing data file: $file"
  grep -vE '^[[:space:]]*(#|$)' "$file"
}

# Safe hostname-like / service-name check
is_safe_token() {
  [[ "$1" =~ ^[A-Za-z0-9._:@/-]+$ ]]
}

parse_global_flags() {
  local args=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) SMP_DRY_RUN=1; shift ;;
      --yes|-y)  SMP_ASSUME_YES=1; shift ;;
      --no-color) SMP_COLOR=0; shift ;;
      --) shift; args+=("$@"); break ;;
      *) args+=("$1"); shift ;;
    esac
  done
  SMP_ARGS=("${args[@]}")
}
