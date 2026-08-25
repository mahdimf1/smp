# shellcheck shell=bash

detect_pkg_family() {
  if command -v apt-get >/dev/null 2>&1; then
    echo apt
  elif command -v dnf >/dev/null 2>&1; then
    echo dnf
  elif command -v yum >/dev/null 2>&1; then
    echo yum
  elif command -v pacman >/dev/null 2>&1; then
    echo pacman
  elif command -v zypper >/dev/null 2>&1; then
    echo zypper
  else
    echo unknown
  fi
}

detect_os_id() {
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    echo "${ID:-unknown}"
  else
    echo unknown
  fi
}

detect_os_pretty() {
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    echo "${PRETTY_NAME:-unknown}"
  else
    uname -s
  fi
}

pkg_install() {
  local family
  family="$(detect_pkg_family)"
  case "$family" in
    apt)    apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
    dnf)    dnf install -y "$@" ;;
    yum)    yum install -y "$@" ;;
    pacman) pacman -Sy --noconfirm "$@" ;;
    zypper) zypper --non-interactive install "$@" ;;
    *) die "Unsupported package manager; install packages manually: $*" ;;
  esac
}

ensure_cmds() {
  local missing=() cmd pkg
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  [[ ${#missing[@]} -eq 0 ]] && return 0
  if ! is_root; then
    die "Missing commands: ${missing[*]}. Install them or re-run as root."
  fi
  log_warn "Installing missing tools: ${missing[*]}"
  local pkgs=()
  local family
  family="$(detect_pkg_family)"
  for cmd in "${missing[@]}"; do
    case "$cmd" in
      dig)
        case "$family" in
          apt) pkgs+=(dnsutils) ;;
          dnf|yum) pkgs+=(bind-utils) ;;
          pacman) pkgs+=(bind) ;;
          zypper) pkgs+=(bind-utils) ;;
        esac
        ;;
      curl) pkgs+=(curl) ;;
      jq) pkgs+=(jq) ;;
      traceroute)
        case "$family" in
          apt) pkgs+=(traceroute) ;;
          *) pkgs+=(traceroute) ;;
        esac
        ;;
      *) pkgs+=("$cmd") ;;
    esac
  done
  pkg_install "${pkgs[@]}"
}
