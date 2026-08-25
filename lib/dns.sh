# shellcheck shell=bash
# DNS: probe without mutating the system; apply via systemd-resolved drop-in
# when available, else write resolv.conf without disabling resolved forever.

dns_probe_ms() {
  local server="$1" domain="$2"
  local out ms
  out="$(dig @"$server" "$domain" A +time=2 +tries=1 +stats 2>/dev/null || true)"
  if ! grep -q "status: NOERROR" <<<"$out"; then
    echo -1
    return
  fi
  ms="$(grep "Query time:" <<<"$out" | awk '{print $4}')"
  [[ "$ms" =~ ^[0-9]+$ ]] && echo "$ms" || echo -1
}

dns_server_ok() {
  local server="$1" domain ms fail=0
  while IFS= read -r domain; do
    [[ -z "$domain" ]] && continue
    ms="$(dns_probe_ms "$server" "$domain")"
    if [[ "$ms" == "-1" ]]; then
      fail=1
      break
    fi
  done < <(read_data_lines "${SMP_ROOT}/data/dns-probe-domains.txt")
  [[ $fail -eq 0 ]]
}

dns_rank_list() {
  local list_file="$1"
  local server ms sum n avg
  ensure_cmds dig
  while IFS= read -r server; do
    [[ -z "$server" ]] && continue
    if ! dns_server_ok "$server"; then
      printf '%s\t%s\n' "fail" "$server"
      continue
    fi
    sum=0
    n=0
    while IFS= read -r domain; do
      [[ -z "$domain" ]] && continue
      ms="$(dns_probe_ms "$server" "$domain")"
      (( sum += ms, n += 1 ))
    done < <(read_data_lines "${SMP_ROOT}/data/dns-probe-domains.txt")
    avg=$((sum / n))
    printf '%s\t%s\n' "$avg" "$server"
  done < <(read_data_lines "$list_file")
}

dns_show() {
  echo "=== resolv.conf ==="
  if [[ -f /etc/resolv.conf ]]; then
    if [[ -L /etc/resolv.conf ]]; then
      echo "symlink -> $(readlink /etc/resolv.conf)"
    fi
    grep -v '^#' /etc/resolv.conf | grep -v '^$' || cat /etc/resolv.conf
  fi
  if command -v resolvectl >/dev/null 2>&1; then
    echo
    echo "=== resolvectl ==="
    resolvectl status 2>/dev/null | head -40 || true
  fi
}

dns_write_resolved_dropin() {
  local servers=("$@")
  local drop="/etc/systemd/resolved.conf.d/99-server-manager-pro.conf"
  local ns line=""
  mkdir -p /etc/systemd/resolved.conf.d
  for ns in "${servers[@]}"; do
    line+="${ns} "
  done
  cat > "$drop" <<EOF
[Resolve]
DNS=${line}
FallbackDNS=
DNSStubListener=yes
EOF
  if systemctl is-enabled --quiet systemd-resolved 2>/dev/null || systemctl is-active --quiet systemd-resolved 2>/dev/null; then
    systemctl restart systemd-resolved
  fi
  log_ok "Wrote $drop and restarted systemd-resolved (service left enabled)."
}

dns_write_resolv_conf() {
  local servers=("$@")
  local ns
  if [[ -L /etc/resolv.conf ]]; then
    log_warn "/etc/resolv.conf is a symlink; writing a real file (symlink target backed up)."
  fi
  {
    echo "# Managed by Server Manager Pro"
    echo "options timeout:2 attempts:3"
    for ns in "${servers[@]}"; do
      echo "nameserver ${ns}"
    done
  } > /etc/resolv.conf
  log_ok "Wrote /etc/resolv.conf"
}

dns_apply() {
  local servers=("$@")
  [[ ${#servers[@]} -gt 0 ]] || die "No DNS servers to apply"
  require_root_for_write
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would apply nameservers: ${servers[*]}"
    if systemctl is-active --quiet systemd-resolved 2>/dev/null; then
      log_info "[dry-run] would use systemd-resolved drop-in (not disable the service)"
    else
      log_info "[dry-run] would write /etc/resolv.conf"
    fi
    return 0
  fi
  backup_file /etc/resolv.conf >/dev/null
  if [[ -f /etc/systemd/resolved.conf ]]; then
    backup_file /etc/systemd/resolved.conf >/dev/null
  fi
  if systemctl is-active --quiet systemd-resolved 2>/dev/null || \
     [[ "$(readlink -f /etc/resolv.conf 2>/dev/null || true)" == *systemd/resolve* ]]; then
    dns_write_resolved_dropin "${servers[@]}"
  else
    dns_write_resolv_conf "${servers[@]}"
  fi
}

dns_restore() {
  require_root_for_write
  local drop="/etc/systemd/resolved.conf.d/99-server-manager-pro.conf"
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would remove $drop and restore resolv.conf from backup"
    return 0
  fi
  if [[ -f "$drop" ]]; then
    rm -f "$drop"
    if systemctl is-active --quiet systemd-resolved 2>/dev/null; then
      systemctl restart systemd-resolved
    fi
    log_ok "Removed resolved drop-in"
  fi
  rollback_latest_for /etc/resolv.conf || true
}

# Ping target used inside Docker with --dns (registry, not a random website).
: "${SMP_DOCKER_PING_IMAGE:=alpine:3.20}"
: "${SMP_DOCKER_PING_HOST:=registry-1.docker.io}"

dns_ensure_docker_ping_image() {
  command -v docker >/dev/null 2>&1 || die "Docker is required to rank tahrim DNS by ping."
  docker info >/dev/null 2>&1 || die "Docker daemon is not running."
  if docker image inspect "$SMP_DOCKER_PING_IMAGE" >/dev/null 2>&1; then
    return 0
  fi
  local tar="${SMP_ROOT}/vendor/images/alpine-3.20.tar"
  if [[ -f "$tar" ]]; then
    log_info "Loading $SMP_DOCKER_PING_IMAGE from local vendor..."
    docker load -i "$tar"
    docker image inspect "$SMP_DOCKER_PING_IMAGE" >/dev/null 2>&1 && return 0
  fi
  log_warn "Pulling $SMP_DOCKER_PING_IMAGE for DNS ping tests..."
  docker pull "$SMP_DOCKER_PING_IMAGE"
}

# ICMP ping to the resolver from Alpine (registry hostnames often drop ICMP).
dns_docker_ping_ms() {
  local server="$1"
  local out rc avg
  set +e
  out="$(timeout 20 docker run --rm "$SMP_DOCKER_PING_IMAGE" \
    ping -c 3 -W 2 "$server" 2>/dev/null)"
  rc=$?
  set -e
  [[ $rc -eq 0 ]] || { echo -1; return; }
  avg="$(grep -oE '[0-9]+(\.[0-9]+)?/[0-9]+(\.[0-9]+)?/[0-9]+(\.[0-9]+)?' <<<"$out" | tail -1 | awk -F/ '{print $2}')"
  if [[ ! "$avg" =~ ^[0-9] ]]; then
    echo -1
    return
  fi
  awk -v a="$avg" 'BEGIN { printf "%d", a + 0.5 }'
}

dns_rank_list_docker() {
  local list_file="$1"
  local server ms q
  ensure_cmds dig
  dns_ensure_docker_ping_image
  while IFS= read -r server; do
    [[ -z "$server" ]] && continue
    q="$(dns_probe_ms "$server" "$SMP_DOCKER_PING_HOST")"
    if [[ "$q" == "-1" ]]; then
      printf '%s\t%s\n' "fail" "$server"
      continue
    fi
    ms="$(dns_docker_ping_ms "$server")"
    if [[ "$ms" == "-1" ]]; then
      printf '%s\t%s\n' "fail" "$server"
    else
      printf '%s\t%s\n' "$ms" "$server"
    fi
  done < <(read_data_lines "$list_file")
}

dns_set_from_file() {
  local list_file="$1"
  local max="${2:-3}"
  local mode="${3:-dig}"
  local ranked avg ip
  local selected=()
  if [[ "$mode" == "docker" ]]; then
    log_info "Tahrim DNS: dig ${SMP_DOCKER_PING_HOST} + Docker ping of each resolver (no system DNS change)..."
    ranked="$(dns_rank_list_docker "$list_file" | sort -n)"
  else
    log_info "Probing resolvers in $list_file (does not change system DNS)..."
    ranked="$(dns_rank_list "$list_file" | sort -n)"
  fi
  echo "$ranked" | while IFS=$'\t' read -r avg ip; do
    if [[ "$avg" == "fail" ]]; then
      printf '  %s  FAIL\n' "$ip"
    else
      printf '  %s  %s ms\n' "$ip" "$avg"
    fi
  done
  while IFS=$'\t' read -r avg ip; do
    [[ "$avg" == "fail" || -z "$ip" ]] && continue
    selected+=("$ip")
    (( ${#selected[@]} >= max )) && break
  done < <(printf '%s\n' "$ranked" | awk -F'\t' '$1 ~ /^[0-9]+$/' | sort -n)
  [[ ${#selected[@]} -gt 0 ]] || die "No working resolvers."
  log_info "Selected: ${selected[*]}"
  if [[ "$SMP_ASSUME_YES" != "1" ]]; then
    confirm "Apply these nameservers?" || return 1
  fi
  dns_apply "${selected[@]}"
}
