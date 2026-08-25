# shellcheck shell=bash
# Package-index update: structured apt sources, no global URL sed.
# Security pockets are never rewritten to a country mirror.

pkg_probe_url_ms() {
  local url="$1"
  local t
  t="$(curl -sS -o /dev/null -w '%{time_total}' --connect-timeout 4 --max-time 8 "$url" || echo 999)"
  awk -v t="$t" 'BEGIN { printf "%d", t * 1000 }'
}

pkg_pick_ubuntu_mirror() {
  local url ms best="" best_ms=999999
  ensure_cmds curl
  while IFS= read -r url; do
    [[ -z "$url" ]] && continue
    ms="$(pkg_probe_url_ms "$url")"
    printf '  %-50s %s ms\n' "$url" "$ms"
    if [[ "$ms" -lt "$best_ms" && "$ms" -lt 8000 ]]; then
      best_ms=$ms
      best=$url
    fi
  done < <(read_data_lines "${SMP_ROOT}/data/ubuntu-mirrors.txt")
  echo "$best"
}

pkg_pick_debian_mirror() {
  local url ms best="" best_ms=999999
  ensure_cmds curl
  while IFS= read -r url; do
    [[ -z "$url" ]] && continue
    ms="$(pkg_probe_url_ms "$url")"
    printf '  %-50s %s ms\n' "$url" "$ms"
    if [[ "$ms" -lt "$best_ms" && "$ms" -lt 8000 ]]; then
      best_ms=$ms
      best=$url
    fi
  done < <(read_data_lines "${SMP_ROOT}/data/debian-mirrors.txt")
  echo "$best"
}

# Replace only archive.ubuntu.com / XX.archive.ubuntu.com URIs; skip security.
pkg_rewrite_ubuntu_sources_list() {
  local mirror="$1" file="$2"
  local tmp
  tmp="$(mktemp)"
  awk -v m="$mirror" '
    /^[[:space:]]*#/ { print; next }
    /security\.ubuntu\.com/ { print; next }
    {
      n = gsub(/https?:\/\/[a-zA-Z0-9._-]*archive\.ubuntu\.com\/ubuntu\/?/, m)
      print
    }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

pkg_rewrite_ubuntu_deb822() {
  local mirror="$1" file="$2"
  local tmp
  tmp="$(mktemp)"
  awk -v m="$mirror" '
    BEGIN { IGNORECASE=1 }
    /^URIs:/ {
      if ($0 ~ /security/) { print; next }
      print "URIs: " m
      next
    }
    { print }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

pkg_update_apt() {
  local id mirror
  id="$(detect_os_id)"
  require_root_for_write
  log_info "Probing archive mirrors for $id (security URIs left unchanged)..."
  case "$id" in
    ubuntu|linuxmint)
      mirror="$(pkg_pick_ubuntu_mirror | tail -1)"
      ;;
    debian)
      mirror="$(pkg_pick_debian_mirror | tail -1)"
      ;;
    *)
      log_warn "Unknown apt distro ($id); running apt-get update only."
      apt-get update
      return 0
      ;;
  esac
  [[ -n "$mirror" && "$mirror" != *ms ]] || die "No fast archive mirror found."
  log_info "Chosen archive mirror: $mirror"
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would rewrite archive URIs only, then apt-get update"
    return 0
  fi
  confirm "Rewrite archive URIs to $mirror and apt-get update?" || return 1
  if [[ -f /etc/apt/sources.list ]]; then
    backup_file /etc/apt/sources.list >/dev/null
    if [[ "$id" == "debian" ]]; then
      local tmp
      tmp="$(mktemp)"
      awk -v m="$mirror" '
        /security\.debian\.org/ { print; next }
        /deb\.debian\.org\/debian-security/ { print; next }
        /debian-security/ { print; next }
        {
          gsub(/https?:\/\/[^ ]+\/debian\/?/, m "/")
          print
        }
      ' /etc/apt/sources.list > "$tmp"
      mv "$tmp" /etc/apt/sources.list
    else
      pkg_rewrite_ubuntu_sources_list "$mirror" /etc/apt/sources.list
    fi
  fi
  if [[ -f /etc/apt/sources.list.d/ubuntu.sources ]]; then
    backup_file /etc/apt/sources.list.d/ubuntu.sources >/dev/null
    pkg_rewrite_ubuntu_deb822 "$mirror" /etc/apt/sources.list.d/ubuntu.sources
  fi
  apt-get update
  log_ok "apt-get update finished."
}

pkg_update_dnf() {
  require_root_for_write
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would run dnf makecache --refresh"
    return 0
  fi
  confirm "Refresh DNF metadata?" || return 1
  dnf makecache --refresh
}

pkg_update_pacman() {
  require_root_for_write
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would run pacman -Sy"
    return 0
  fi
  confirm "Sync pacman databases (pacman -Sy)?" || return 1
  pacman -Sy
}

pkg_update() {
  local family
  family="$(detect_pkg_family)"
  case "$family" in
    apt) pkg_update_apt ;;
    dnf|yum) pkg_update_dnf ;;
    pacman) pkg_update_pacman ;;
    zypper)
      require_root_for_write
      [[ "$SMP_DRY_RUN" == "1" ]] && { log_info "[dry-run] zypper refresh"; return 0; }
      zypper refresh
      ;;
    *) die "No supported package manager." ;;
  esac
}
