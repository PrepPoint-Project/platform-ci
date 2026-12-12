#!/usr/bin/env bash
# Writes pending-update and reboot-required metrics for node_exporter's
# textfile collector. Alerts: OSRebootRequired, OSSecurityUpdatesPending.
set -euo pipefail
dir="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile}"
tmp="$(mktemp "$dir/.os_updates.XXXXXX")"
upgradable=$(apt list --upgradable 2>/dev/null | grep -c upgradable || true)
security=$(apt list --upgradable 2>/dev/null | grep -c -- '-security' || true)
reboot=0; [ -f /var/run/reboot-required ] && reboot=1
{
  echo "# HELP os_updates_pending Packages with an update available."
  echo "# TYPE os_updates_pending gauge"
  echo "os_updates_pending{type=\"all\"} $upgradable"
  echo "os_updates_pending{type=\"security\"} $security"
  echo "# HELP os_reboot_required 1 when the OS asks for a reboot."
  echo "# TYPE os_reboot_required gauge"
  echo "os_reboot_required $reboot"
} > "$tmp"
chmod 644 "$tmp"
mv "$tmp" "$dir/os_updates.prom"
