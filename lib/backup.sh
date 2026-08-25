# shellcheck shell=bash

SMP_BACKUP_DIR="${SMP_BACKUP_DIR:-/var/backups/server-manager-pro}"

backup_file() {
  local src="$1"
  local stamp tag dest
  [[ -e "$src" ]] || return 0
  require_root_for_write
  stamp="$(date +%Y%m%d-%H%M%S)"
  tag="$(echo "$src" | tr '/' '_')"
  mkdir -p "$SMP_BACKUP_DIR"
  dest="${SMP_BACKUP_DIR}/${stamp}${tag}"
  if [[ -L "$src" ]]; then
    readlink -n "$src" > "${dest}.symlink"
    cp -a "$src" "$dest" 2>/dev/null || true
  else
    cp -a "$src" "$dest"
  fi
  printf '%s' "$dest"
  echo "$src	$dest" >> "${SMP_BACKUP_DIR}/manifest.tsv"
  log_mute "Backup: $src -> $dest"
}

list_backups() {
  if [[ ! -f "${SMP_BACKUP_DIR}/manifest.tsv" ]]; then
    log_warn "No backups recorded in ${SMP_BACKUP_DIR}"
    return 0
  fi
  cat "${SMP_BACKUP_DIR}/manifest.tsv"
}

rollback_latest_for() {
  local src="$1"
  local dest
  require_root_for_write
  [[ -f "${SMP_BACKUP_DIR}/manifest.tsv" ]] || die "No backup manifest"
  dest="$(awk -F'\t' -v s="$src" '$1==s {d=$2} END{print d}' "${SMP_BACKUP_DIR}/manifest.tsv")"
  [[ -n "$dest" && -e "$dest" ]] || die "No backup found for $src"
  if [[ "$SMP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] would restore $dest -> $src"
    return 0
  fi
  if [[ -f "${dest}.symlink" ]]; then
    log_warn "Original was a symlink; restoring file contents to $src"
  fi
  cp -a "$dest" "$src"
  log_ok "Restored $src from $dest"
}
