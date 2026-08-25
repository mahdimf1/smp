# shellcheck shell=bash

docker_merge_mirrors() {
  local json_file="/etc/docker/daemon.json"
  local mirrors=("$@")
  local tmp arr
  require_root_for_write
  mkdir -p /etc/docker
  ensure_cmds jq
  arr="$(printf '%s\n' "${mirrors[@]}" | jq -R . | jq -s .)"
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would merge registry-mirrors into $json_file:"
    echo "$arr"
    return 0
  fi
  backup_file "$json_file" >/dev/null || true
  if [[ -f "$json_file" && -s "$json_file" ]]; then
    tmp="$(mktemp)"
    if ! jq --argjson m "$arr" '.["registry-mirrors"] = $m' "$json_file" > "$tmp"; then
      rm -f "$tmp"
      die "daemon.json is not valid JSON; fix it then retry (backup already stored)."
    fi
    mv "$tmp" "$json_file"
  else
    jq -n --argjson m "$arr" '{ "registry-mirrors": $m }' > "$json_file"
  fi
  log_ok "Updated $json_file (other keys preserved)."
  if systemctl is-active --quiet docker 2>/dev/null; then
    if confirm "Restart Docker to apply mirrors?"; then
      systemctl restart docker
      log_ok "Docker restarted."
    else
      log_warn "Mirrors written; restart Docker later."
    fi
  fi
}

docker_test_mirror() {
  local url="${1%/}"
  local code
  code="$(curl -sS -o /dev/null -w '%{http_code}' --connect-timeout 4 --max-time 8 "${url}/v2/" || echo 000)"
  case "$code" in
    200|301|302|401) echo OK ;;
    *) echo FAIL ;;
  esac
}

docker_setup_mirrors() {
  ensure_cmds curl
  local url st working=()
  log_info "Testing Docker registry mirrors (HTTP /v2/ only)..."
  while IFS= read -r url; do
    [[ -z "$url" ]] && continue
    st="$(docker_test_mirror "$url")"
    printf '  %-40s %s\n' "$url" "$st"
    [[ "$st" == "OK" ]] && working+=("$url")
  done < <(read_data_lines "${SMP_ROOT}/data/docker-mirrors.txt")
  [[ ${#working[@]} -gt 0 ]] || die "No reachable Docker mirrors."
  if [[ "$SMP_ASSUME_YES" != "1" ]]; then
    confirm "Merge ${#working[@]} mirrors into daemon.json?" || return 1
  fi
  docker_merge_mirrors "${working[@]}"
}

docker_install_offline() {
  require_root_for_write
  local debdir="${SMP_ROOT}/vendor/docker-deb"
  local family
  family="$(detect_pkg_family)"
  [[ "$family" == "apt" ]] || die "Offline .deb install only supported on apt (Debian/Ubuntu)."
  shopt -s nullglob
  local debs=( "$debdir"/*.deb )
  shopt -u nullglob
  [[ ${#debs[@]} -gt 0 ]] || die "No packages in $debdir (see vendor/README.md)."
  if command -v docker >/dev/null 2>&1; then
    log_ok "Docker already installed: $(docker --version)"
    log_info "Offline packages present: ${#debs[@]} .deb files"
    return 0
  fi
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would dpkg -i ${debs[*]}"
    return 0
  fi
  confirm "Install Docker from bundled offline .deb packages?" || return 1
  log_info "Installing ${#debs[@]} packages from $debdir ..."
  dpkg -i "${debs[@]}" || apt-get -f install -y
  systemctl enable --now docker 2>/dev/null || true
  command -v docker >/dev/null 2>&1 || die "Docker install from offline debs failed."
  log_ok "Docker installed offline: $(docker --version)"
}

docker_install() {
  require_root_for_write
  if command -v docker >/dev/null 2>&1; then
    log_ok "Docker already installed: $(docker --version)"
    return 0
  fi
  # Prefer bundled offline debs when present
  if compgen -G "${SMP_ROOT}/vendor/docker-deb/*.deb" >/dev/null 2>&1; then
    log_info "Found offline Docker packages under vendor/docker-deb/"
    docker_install_offline
    return $?
  fi
  local family
  family="$(detect_pkg_family)"
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would install docker via $family (distro packages, not get.docker.com)"
    return 0
  fi
  confirm "Install Docker from distro repositories?" || return 1
  case "$family" in
    apt)
      pkg_install docker.io docker-compose || pkg_install docker.io
      ;;
    dnf|yum)
      pkg_install docker || pkg_install moby-engine
      ;;
    pacman)
      pkg_install docker docker-compose
      ;;
    zypper)
      pkg_install docker
      ;;
    *) die "Cannot install Docker automatically on this distro." ;;
  esac
  systemctl enable --now docker 2>/dev/null || true
  log_ok "Docker install attempted via $family packages."
}

docker_load_vendor_image() {
  local tar="$1" ref="$2"
  [[ -f "$tar" ]] || return 1
  log_info "Loading image from offline archive: $tar"
  docker load -i "$tar"
  # Ensure expected tag exists if load only restored ID
  if [[ -n "$ref" ]] && ! docker image inspect "$ref" >/dev/null 2>&1; then
    local id
    id="$(docker load -i "$tar" 2>/dev/null | awk '/Loaded image/ {print $NF; exit}')"
    [[ -n "$id" ]] && docker tag "$id" "$ref" 2>/dev/null || true
  fi
  docker image inspect "$ref" >/dev/null 2>&1
}

docker_safe_stop_all() {
  command -v docker >/dev/null 2>&1 || die "Docker not installed"
  local ids
  mapfile -t ids < <(docker ps -q)
  [[ ${#ids[@]} -gt 0 ]] || { log_warn "No running containers."; return 0; }
  docker ps --format 'table {{.ID}}\t{{.Names}}\t{{.Image}}'
  confirm "Stop ALL running containers?" || return 1
  docker stop "${ids[@]}"
  log_ok "Stopped ${#ids[@]} containers."
}

docker_prune_dangling() {
  command -v docker >/dev/null 2>&1 || die "Docker not installed"
  confirm "Prune dangling images, stopped containers, unused networks? (not -a)" || return 1
  docker system prune -f
}

docker_menu_list() {
  command -v docker >/dev/null 2>&1 || die "Docker not installed"
  docker ps -a --format 'table {{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}'
}
