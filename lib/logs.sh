# shellcheck shell=bash

logs_journal() { journalctl -n 80 --no-pager; }
logs_kernel()  { dmesg | tail -80; }
logs_auth() {
  if [[ -f /var/log/auth.log ]]; then tail -80 /var/log/auth.log
  elif [[ -f /var/log/secure ]]; then tail -80 /var/log/secure
  else journalctl -u ssh -u sshd -n 80 --no-pager
  fi
}
logs_errors() { journalctl -p err -n 50 --no-pager; }
