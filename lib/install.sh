# shellcheck shell=bash
# Install Server Manager Pro system-wide as `smp`.

: "${SMP_INSTALL_PREFIX:=/opt/server-manager-pro}"
: "${SMP_BIN_LINK:=/usr/local/bin/smp}"

smp_install() {
  require_root_for_write
  local src="$SMP_ROOT"
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would sync $src -> $SMP_INSTALL_PREFIX and link $SMP_BIN_LINK"
    return 0
  fi
  if [[ "$src" == "$SMP_INSTALL_PREFIX" ]]; then
    log_info "Already running from $SMP_INSTALL_PREFIX"
  else
    mkdir -p "$SMP_INSTALL_PREFIX"
    if command -v rsync >/dev/null 2>&1; then
      rsync -a --delete \
        --exclude '.git/' \
        --exclude '*.pyc' \
        --exclude '__pycache__/' \
        "$src/" "$SMP_INSTALL_PREFIX/"
    else
      find "$SMP_INSTALL_PREFIX" -mindepth 1 -maxdepth 1 ! -name 'vendor' -exec rm -rf {} + 2>/dev/null || true
      cp -a "$src"/. "$SMP_INSTALL_PREFIX/"
    fi
    log_ok "Synced package to $SMP_INSTALL_PREFIX"
  fi
  chmod +x "$SMP_INSTALL_PREFIX/smp" \
    "$SMP_INSTALL_PREFIX/server_manager_pro.sh" \
    "$SMP_INSTALL_PREFIX/lib/proxy_link_to_xray.py" 2>/dev/null || true
  ln -sfn "$SMP_INSTALL_PREFIX/smp" "$SMP_BIN_LINK"
  log_ok "Installed command: $SMP_BIN_LINK -> $SMP_INSTALL_PREFIX/smp"
  echo
  echo "Run:  smp"
  echo "Or:   $SMP_INSTALL_PREFIX/smp"
}

smp_uninstall() {
  require_root_for_write
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would remove $SMP_BIN_LINK and optionally $SMP_INSTALL_PREFIX"
    return 0
  fi
  rm -f "$SMP_BIN_LINK"
  if [[ -d "$SMP_INSTALL_PREFIX" ]] && confirm "Also remove $SMP_INSTALL_PREFIX ?"; then
    rm -rf "$SMP_INSTALL_PREFIX"
    log_ok "Removed $SMP_INSTALL_PREFIX"
  fi
  log_ok "Unlinked smp command."
}

smp_install_status() {
  echo "Source tree : $SMP_ROOT"
  echo "Install dir : $SMP_INSTALL_PREFIX"
  echo "Command     : $SMP_BIN_LINK"
  if [[ -L "$SMP_BIN_LINK" || -e "$SMP_BIN_LINK" ]]; then
    echo "Link target : $(readlink -f "$SMP_BIN_LINK" 2>/dev/null || true)"
    command -v smp >/dev/null 2>&1 && echo "PATH smp    : $(command -v smp)"
  else
    echo "Link target : (not installed)"
  fi
  echo
  echo "Offline vendor:"
  ls -lh "${SMP_ROOT}/vendor/images/" 2>/dev/null || echo "  (no images)"
  ls -lh "${SMP_ROOT}/vendor/docker-deb/"*.deb 2>/dev/null | awk '{print "  "$9" "$5}' || echo "  (no docker debs)"
}
