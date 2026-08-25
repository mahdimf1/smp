# shellcheck shell=bash

tui_header() {
  clear
  printf '%b\n' "${C_PRI}${C_BOLD}Server Manager Pro 2.0${C_NC}  ${C_MUTE}$(detect_os_pretty) | $(detect_pkg_family)${C_NC}"
  echo
}

tui_main() {
  local choice
  while true; do
    tui_header
    cat <<EOF
  1) System resources
  2) DNS (probe + apply, no resolved kill)
  3) Package index / archive mirror
  4) Docker
  5) Services
  6) Network
  7) Logs
  8) Show backups
  9) Proxy (Xray / Docker)
 10) Install / uninstall (smp command)
  0) Exit
EOF
    printf '%b' "${C_INFO}Select [0-10]: ${C_NC}"
    read -r choice
    case "$choice" in
      1) clear; show_resources; press_enter ;;
      2) tui_dns ;;
      3) clear; pkg_update; press_enter ;;
      4) tui_docker ;;
      5) tui_services ;;
      6) tui_network ;;
      7) tui_logs ;;
      8) clear; list_backups; press_enter ;;
      9) tui_proxy ;;
      10) tui_install ;;
      0) echo "Goodbye."; exit 0 ;;
      *) log_err "Invalid option"; sleep 1 ;;
    esac
  done
}

tui_install() {
  local c
  while true; do
    tui_header
    cat <<EOF
  Install
  1) Status
  2) Install system command (smp)
  3) Uninstall
  0) Back
EOF
    printf '%b' "${C_INFO}Select: ${C_NC}"
    read -r c
    case "$c" in
      1) clear; smp_install_status; press_enter ;;
      2) clear; smp_install; press_enter ;;
      3) clear; smp_uninstall; press_enter ;;
      0) return ;;
    esac
  done
}

tui_proxy() {
  local c link
  while true; do
    tui_header
    cat <<EOF
  Proxy (teddysun/xray)
  Local: socks5h://127.0.0.1:${SMP_PROXY_SOCKS_PORT}  http://127.0.0.1:${SMP_PROXY_HTTP_PORT}

  1) Status / probe
  2) Set share link (vless/vmess/trojan/ss) and connect
  3) Start
  4) Stop
  5) Restart
  6) Logs
  7) Enable Docker daemon proxy (pulls via Xray)
  8) Disable Docker daemon proxy
  9) Test URL via proxy
  0) Back
EOF
    printf '%b' "${C_INFO}Select: ${C_NC}"
    read -r c
    case "$c" in
      1) clear; proxy_status; press_enter ;;
      2) clear; proxy_set_link; press_enter ;;
      3) clear; proxy_start; press_enter ;;
      4) clear; proxy_stop; press_enter ;;
      5) clear; proxy_restart; press_enter ;;
      6) clear; proxy_logs; press_enter ;;
      7) clear; proxy_docker_enable; press_enter ;;
      8) clear; proxy_docker_disable; press_enter ;;
      9)
        clear
        printf 'URL [https://ghcr.io/v2/]: '
        read -r link
        proxy_test "${link:-https://ghcr.io/v2/}"
        press_enter
        ;;
      0) return ;;
    esac
  done
}

tui_dns() {
  local c
  while true; do
    tui_header
    cat <<EOF
  DNS
  1) Show current
  2) Set Iranian list (probed)
  3) Set tahrim DNS (Docker ping, best RTT)
  4) Restore / remove drop-in
  0) Back
EOF
    printf '%b' "${C_INFO}Select: ${C_NC}"
    read -r c
    case "$c" in
      1) clear; dns_show; press_enter ;;
      2) clear; dns_set_from_file "${SMP_ROOT}/data/dns-iran.txt"; press_enter ;;
      3) clear; dns_set_from_file "${SMP_ROOT}/data/dns-tahrimshekan.txt" 3 docker; press_enter ;;
      4) clear; dns_restore; press_enter ;;
      0) return ;;
    esac
  done
}

tui_docker() {
  local c
  while true; do
    tui_header
    cat <<EOF
  Docker
  1) Install (offline vendor debs if present, else distro repos)
  2) Install offline only (vendor/docker-deb)
  3) List containers
  4) Setup registry mirrors (merge JSON)
  5) Stop all running containers
  6) Prune dangling (not prune -a)
  0) Back
EOF
    printf '%b' "${C_INFO}Select: ${C_NC}"
    read -r c
    case "$c" in
      1) clear; docker_install; press_enter ;;
      2) clear; docker_install_offline; press_enter ;;
      3) clear; docker_menu_list 2>/dev/null || log_err "Docker not installed"; press_enter ;;
      4) clear; docker_setup_mirrors; press_enter ;;
      5) clear; docker_safe_stop_all; press_enter ;;
      6) clear; docker_prune_dangling; press_enter ;;
      0) return ;;
    esac
  done
}

tui_services() {
  local c name
  while true; do
    tui_header
    cat <<EOF
  Services
  1) List running
  2) Status
  3) Start
  4) Stop (confirms critical units)
  5) Restart
  6) Logs (last 80, not follow)
  0) Back
EOF
    printf '%b' "${C_INFO}Select: ${C_NC}"
    read -r c
    case "$c" in
      1) clear; systemctl list-units --type=service --state=running --no-pager; press_enter ;;
      2|3|4|5|6)
        printf 'Service name: '
        read -r name
        clear
        case "$c" in
          2) systemctl status "$name" --no-pager ;;
          3) service_do start "$name" ;;
          4) service_do stop "$name" ;;
          5) service_do restart "$name" ;;
          6) service_logs "$name" ;;
        esac
        press_enter
        ;;
      0) return ;;
    esac
  done
}

tui_network() {
  local c host
  while true; do
    tui_header
    cat <<EOF
  Network
  1) Interfaces
  2) Listening ports
  3) Internet check (9.9.9.9)
  4) Ping host
  5) Traceroute
  0) Back
EOF
    printf '%b' "${C_INFO}Select: ${C_NC}"
    read -r c
    case "$c" in
      1) clear; network_ifaces; press_enter ;;
      2) clear; network_listen; press_enter ;;
      3) clear; network_ping_check; press_enter ;;
      4) printf 'Host: '; read -r host; clear; network_ping_host "$host"; press_enter ;;
      5) printf 'Host: '; read -r host; clear; network_trace "$host"; press_enter ;;
      0) return ;;
    esac
  done
}

tui_logs() {
  local c
  while true; do
    tui_header
    cat <<EOF
  Logs (paged, not follow)
  1) Journal
  2) Kernel
  3) Auth
  4) Errors
  0) Back
EOF
    printf '%b' "${C_INFO}Select: ${C_NC}"
    read -r c
    case "$c" in
      1) clear; logs_journal; press_enter ;;
      2) clear; logs_kernel; press_enter ;;
      3) clear; logs_auth; press_enter ;;
      4) clear; logs_errors; press_enter ;;
      0) return ;;
    esac
  done
}
