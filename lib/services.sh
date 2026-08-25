# shellcheck shell=bash

CRITICAL_SERVICES='^(ssh|sshd|networking|NetworkManager|systemd-networkd|dbus)(\.service)?$'

service_guard() {
  local name="$1" action="$2"
  is_safe_token "$name" || die "Invalid service name"
  if [[ "$action" =~ ^(stop|disable)$ && "$name" =~ $CRITICAL_SERVICES ]]; then
    confirm "Refusing silent $action on critical unit $name. Type y to proceed anyway." || return 1
  fi
  return 0
}

service_do() {
  local action="$1" name="$2"
  [[ -n "$name" ]] || die "Service name required"
  service_guard "$name" "$action" || return 1
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] systemctl $action $name"
    return 0
  fi
  systemctl "$action" "$name"
}

service_logs() {
  local name="$1"
  is_safe_token "$name" || die "Invalid service name"
  journalctl -u "$name" -n 80 --no-pager
}
