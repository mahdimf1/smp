# shellcheck shell=bash

network_ifaces() { ip -br addr; }
network_listen() { ss -tuln; }
network_ping_check() {
  ping -c 2 -W 3 9.9.9.9 >/dev/null 2>&1 && log_ok "ICMP to 9.9.9.9 ok" || log_err "ICMP to 9.9.9.9 failed"
}
network_ping_host() {
  is_safe_token "$1" || die "Invalid host"
  ping -c 4 "$1"
}
network_trace() {
  is_safe_token "$1" || die "Invalid host"
  if command -v traceroute >/dev/null 2>&1; then
    traceroute "$1"
  else
    log_warn "traceroute not installed"
  fi
}
