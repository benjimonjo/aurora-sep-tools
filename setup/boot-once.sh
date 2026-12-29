#!/usr/bin/env bash
# Boot the built -sep kernel once on the next reboot (default entry unchanged).
# usage: setup/boot-once.sh [--reboot]
set -euo pipefail
. "$(dirname "$0")/../config.sh"
KVER="$(kernel_release)"
ENTRY="$(cat /etc/machine-id)-$KVER"
sudo test -f "/boot/loader/entries/$ENTRY.conf" || { echo "no boot entry for $KVER; install it first" >&2; exit 1; }
sudo grub2-reboot "$ENTRY"
sudo grub2-editenv list | grep "^next_entry="
[[ "${1:-}" == --reboot ]] && sudo reboot
