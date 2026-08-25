# shellcheck shell=bash

cpu_usage_pct() {
  local idle
  # /proc/stat is locale-stable (unlike top Cpu(s) lines).
  read -r _ a b c idle rest < /proc/stat
  local total=$((a + b + c + idle))
  sleep 0.3
  read -r _ a2 b2 c2 idle2 rest2 < /proc/stat
  local total2=$((a2 + b2 + c2 + idle2))
  local dt=$((total2 - total)) di=$((idle2 - idle))
  if (( dt <= 0 )); then echo 0; return; fi
  echo $(( (100 * (dt - di)) / dt ))
}

show_resources() {
  local host os kernel ip arch cores pct mem_total mem_used mem_pct
  host="$(hostname)"
  os="$(detect_os_pretty)"
  kernel="$(uname -r)"
  ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
  arch="$(uname -m)"
  cores="$(nproc 2>/dev/null || echo 1)"
  pct="$(cpu_usage_pct)"
  mem_total="$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
  mem_used="$(awk '/MemAvailable/ {avail=$2} /MemTotal/ {tot=$2} END {print tot-avail}' /proc/meminfo)"
  mem_pct=$((mem_used * 100 / mem_total))

  printf '%s\n' "Server Manager Pro 2.0"
  printf 'Host: %s  OS: %s  Kernel: %s\n' "$host" "$os" "$kernel"
  printf 'IP: %s  Arch: %s  Pkg: %s\n' "${ip:--}" "$arch" "$(detect_pkg_family)"
  echo
  printf 'CPU (%s cores): %s%%  ' "$cores" "$pct"
  bar "$pct"
  echo
  printf 'Memory: %s / %s kB (%s%%)  ' "$mem_used" "$mem_total" "$mem_pct"
  bar "$mem_pct"
  echo
  echo
  echo "Disk:"
  df -hP -x tmpfs -x devtmpfs -x squashfs | awk 'NR==1 || /^\/dev/ || $6=="/" {print}'
  echo
  echo "Network (RX/TX bytes from /sys):"
  local iface
  for iface in /sys/class/net/*; do
    local n
    n="$(basename "$iface")"
    [[ "$n" == "lo" ]] && continue
    printf '  %s  RX=%s  TX=%s\n' "$n" "$(cat "$iface/statistics/rx_bytes")" "$(cat "$iface/statistics/tx_bytes")"
  done
  echo
  echo "Top CPU:"
  ps -eo user,pcpu,comm --sort=-pcpu | head -6
  echo
  echo "Top MEM:"
  ps -eo user,pmem,comm --sort=-pmem | head -6
}
