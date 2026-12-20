#!/bin/sh
# Patch posture reporter (ADR 57) — one JSON line to stdout, captured by journald under
# SyslogIdentifier=patch-posture and shipped to VictoriaLogs by Fluent Bit (ADR 36).
set -u

host="$(hostname -s)"
pending=0
security=0
error="null"
reboot_required=false
kernel_running="$(uname -r)"
kernel_installed=""
index_age_hours=""

if command -v apt-get >/dev/null 2>&1; then
  if sim="$(apt-get --simulate dist-upgrade 2>/dev/null)"; then
    pending="$(printf '%s\n' "$sim" | grep -c '^Inst ' || true)"
    security="$(printf '%s\n' "$sim" | grep '^Inst ' | grep -ci -- '-security' || true)"
  else
    # A failed simulation must not read as a clean host — report the counts as unknown.
    pending="null"
    security="null"
    error='"apt-simulate-failed"'
  fi
  if [ -d /var/lib/apt/lists ]; then
    newest="$(find /var/lib/apt/lists -maxdepth 1 -type f -printf '%T@\n' 2>/dev/null | sort -n | tail -1)"
    if [ -n "$newest" ]; then
      index_age_hours=$(( ($(date +%s) - ${newest%.*}) / 3600 ))
    fi
  fi
fi

[ -e /var/run/reboot-required ] && reboot_required=true

# LXC guests share the host kernel — /boot holds no vmlinuz-* there, so no drift is reported.
installed="$(ls /boot/vmlinuz-* 2>/dev/null | sed 's|.*/vmlinuz-||' | sort -V | tail -1)"
[ -n "$installed" ] && kernel_installed="$installed"

printf '{"host":"%s","pending":%s,"security":%s,"reboot_required":%s,"kernel_running":"%s","kernel_installed":"%s","index_age_hours":%s,"error":%s}\n' \
  "$host" "$pending" "$security" "$reboot_required" "$kernel_running" "$kernel_installed" \
  "${index_age_hours:-null}" "$error"
