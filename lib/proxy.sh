# shellcheck shell=bash
# Outbound Xray proxy via teddysun/xray + optional Docker daemon HTTP(S)_PROXY.

: "${SMP_PROXY_DIR:=/var/lib/server-manager-pro/proxy}"
: "${SMP_XRAY_IMAGE:=teddysun/xray:latest}"
: "${SMP_XRAY_NAME:=smp-xray}"
: "${SMP_PROXY_SOCKS_PORT:=17808}"
: "${SMP_PROXY_HTTP_PORT:=17809}"
: "${SMP_DOCKER_PROXY_DROPIN:=/etc/systemd/system/docker.service.d/http-proxy.conf}"

proxy_need_docker() {
  command -v docker >/dev/null 2>&1 || die "Docker is required for the Xray proxy container."
  docker info >/dev/null 2>&1 || die "Docker daemon is not running."
}

proxy_dirs() {
  mkdir -p "$SMP_PROXY_DIR"
}

proxy_http_url()  { echo "http://127.0.0.1:${SMP_PROXY_HTTP_PORT}"; }
proxy_socks_url() { echo "socks5h://127.0.0.1:${SMP_PROXY_SOCKS_PORT}"; }

proxy_status() {
  proxy_need_docker
  echo "Container: ${SMP_XRAY_NAME}"
  if docker ps -a --format '{{.Names}}' | grep -qx "$SMP_XRAY_NAME"; then
    docker ps -a --filter "name=^/${SMP_XRAY_NAME}$" --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
  else
    log_warn "Container not created yet."
  fi
  echo
  echo "Local endpoints:"
  echo "  SOCKS5  $(proxy_socks_url)"
  echo "  HTTP    $(proxy_http_url)"
  echo
  if [[ -f "$SMP_PROXY_DIR/link.txt" ]]; then
    echo "Saved link: $(head -c 80 "$SMP_PROXY_DIR/link.txt")..."
  else
    echo "Saved link: (none)"
  fi
  echo
  if [[ -f "$SMP_DOCKER_PROXY_DROPIN" ]]; then
    echo "Docker daemon proxy: ENABLED"
    cat "$SMP_DOCKER_PROXY_DROPIN"
  else
    echo "Docker daemon proxy: disabled"
  fi
  echo
  echo "Quick probe (via HTTP proxy):"
  if curl -sS -o /dev/null -w '  ghcr.io -> %{http_code} (%{time_total}s)\n' \
      --connect-timeout 6 --max-time 12 -x "$(proxy_http_url)" https://ghcr.io/v2/ 2>/dev/null; then
    :
  else
    echo "  ghcr.io -> FAIL (proxy down or outbound unreachable)"
  fi
}

proxy_write_config_from_link() {
  local link="$1"
  local cfg
  proxy_dirs
  require_root_for_write
  [[ -n "$link" ]] || die "Empty share link."
  need_cmd python3
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would parse link and write ${SMP_PROXY_DIR}/config.json"
    python3 "${SMP_ROOT}/lib/proxy_link_to_xray.py" "$link" >/dev/null
    return 0
  fi
  cfg="$(python3 "${SMP_ROOT}/lib/proxy_link_to_xray.py" "$link")" || die "Failed to parse share link."
  printf '%s\n' "$cfg" > "${SMP_PROXY_DIR}/config.json"
  printf '%s\n' "$link" > "${SMP_PROXY_DIR}/link.txt"
  chmod 600 "${SMP_PROXY_DIR}/config.json" "${SMP_PROXY_DIR}/link.txt"
  log_ok "Wrote Xray config to ${SMP_PROXY_DIR}/config.json"
}

proxy_ensure_image() {
  proxy_need_docker
  if docker image inspect "$SMP_XRAY_IMAGE" >/dev/null 2>&1; then
    return 0
  fi
  local tar="${SMP_ROOT}/vendor/images/teddysun-xray-latest.tar"
  if [[ -f "$tar" ]]; then
    log_info "Loading teddysun/xray from local vendor (no download)..."
    docker load -i "$tar"
    if ! docker image inspect "$SMP_XRAY_IMAGE" >/dev/null 2>&1; then
      # tag whatever was loaded
      local loaded
      loaded="$(docker images teddysun/xray --format '{{.Repository}}:{{.Tag}}' | head -1)"
      [[ -n "$loaded" && "$loaded" != "$SMP_XRAY_IMAGE" ]] && docker tag "$loaded" "$SMP_XRAY_IMAGE"
    fi
    docker image inspect "$SMP_XRAY_IMAGE" >/dev/null 2>&1 && return 0
  fi
  log_warn "Offline image missing; pulling ${SMP_XRAY_IMAGE}..."
  docker pull "$SMP_XRAY_IMAGE"
}

proxy_start() {
  proxy_need_docker
  proxy_dirs
  require_root_for_write
  [[ -f "${SMP_PROXY_DIR}/config.json" ]] || die "No config yet. Set a share link first."
  proxy_ensure_image
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would run container ${SMP_XRAY_NAME} on :${SMP_PROXY_SOCKS_PORT}/:${SMP_PROXY_HTTP_PORT}"
    return 0
  fi
  if docker ps -a --format '{{.Names}}' | grep -qx "$SMP_XRAY_NAME"; then
    docker rm -f "$SMP_XRAY_NAME" >/dev/null 2>&1 || true
  fi
  docker run -d --name "$SMP_XRAY_NAME" --restart unless-stopped \
    -p "127.0.0.1:${SMP_PROXY_SOCKS_PORT}:10808" \
    -p "127.0.0.1:${SMP_PROXY_HTTP_PORT}:10809" \
    -v "${SMP_PROXY_DIR}/config.json:/etc/xray/config.json:ro" \
    "$SMP_XRAY_IMAGE"
  sleep 1
  if docker ps --format '{{.Names}}' | grep -qx "$SMP_XRAY_NAME"; then
    log_ok "Xray proxy running (${SMP_XRAY_NAME})."
    log_info "SOCKS $(proxy_socks_url)  |  HTTP $(proxy_http_url)"
  else
    docker logs "$SMP_XRAY_NAME" 2>&1 | tail -30 || true
    die "Container failed to start."
  fi
}

proxy_stop() {
  proxy_need_docker
  if docker ps -a --format '{{.Names}}' | grep -qx "$SMP_XRAY_NAME"; then
    docker rm -f "$SMP_XRAY_NAME" >/dev/null
    log_ok "Stopped and removed ${SMP_XRAY_NAME}."
  else
    log_warn "Container not present."
  fi
}

proxy_restart() {
  proxy_stop
  proxy_start
}

proxy_logs() {
  proxy_need_docker
  docker logs --tail 80 "$SMP_XRAY_NAME" 2>&1 || die "No logs (container missing?)."
}

proxy_set_link() {
  local link="${1:-}"
  if [[ -z "$link" ]]; then
    printf 'Paste Xray share link (vless/vmess/trojan/ss): '
    read -r link
  fi
  proxy_write_config_from_link "$link"
  if [[ "$SMP_ASSUME_YES" == "1" ]] || confirm "Start/restart Xray container now?"; then
    proxy_restart
  fi
}

proxy_docker_enable() {
  require_root_for_write
  local http
  http="$(proxy_http_url)"
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would point Docker daemon at $http"
    return 0
  fi
  # Ensure proxy is up
  if ! docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "$SMP_XRAY_NAME"; then
    log_warn "Xray container not running; starting..."
    proxy_start
  fi
  mkdir -p "$(dirname "$SMP_DOCKER_PROXY_DROPIN")"
  backup_file "$SMP_DOCKER_PROXY_DROPIN" >/dev/null 2>&1 || true
  cat > "$SMP_DOCKER_PROXY_DROPIN" <<EOF
[Service]
Environment="HTTP_PROXY=${http}"
Environment="HTTPS_PROXY=${http}"
Environment="NO_PROXY=localhost,127.0.0.1,::1,docker.ir,*.ir"
EOF
  systemctl daemon-reload
  if confirm "Restart Docker daemon to apply proxy? (running containers briefly restart)"; then
    systemctl restart docker
    # smp-xray has --restart unless-stopped; wait for it
    sleep 2
    docker start "$SMP_XRAY_NAME" >/dev/null 2>&1 || proxy_start
    log_ok "Docker daemon proxy enabled -> ${http}"
  else
    log_warn "Drop-in written; restart Docker later for it to take effect."
  fi
}

proxy_docker_disable() {
  require_root_for_write
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would remove $SMP_DOCKER_PROXY_DROPIN"
    return 0
  fi
  if [[ -f "$SMP_DOCKER_PROXY_DROPIN" ]]; then
    backup_file "$SMP_DOCKER_PROXY_DROPIN" >/dev/null || true
    rm -f "$SMP_DOCKER_PROXY_DROPIN"
    systemctl daemon-reload
    if confirm "Restart Docker daemon to clear proxy?"; then
      systemctl restart docker
      log_ok "Docker daemon proxy disabled."
    else
      log_warn "Drop-in removed; restart Docker later."
    fi
  else
    log_warn "Docker proxy drop-in not present."
  fi
}

proxy_test() {
  local url="${1:-https://ghcr.io/v2/}"
  log_info "Direct:"
  curl -sS -o /dev/null -w '  %{http_code} %{time_total}s\n' --connect-timeout 5 --max-time 10 "$url" || echo "  FAIL"
  log_info "Via $(proxy_http_url):"
  curl -sS -o /dev/null -w '  %{http_code} %{time_total}s\n' --connect-timeout 5 --max-time 12 -x "$(proxy_http_url)" "$url" || echo "  FAIL"
}
