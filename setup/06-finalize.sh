#!/usr/bin/env bash
# Make Touch ID permanent. Run only after an enrolled finger still matches
# after a reboot (see README, "Test").
#  1. the -sep kernel becomes the default
#  2. aurora-sep.service loads the SEP driver (with xART writes) at every boot
#  3. fprintd starts after it (Wants=, so fprintd still runs if the SEP fails)
#  4. fingerprint auth for sudo, login, the KDE lock screen/SDDM and polkit via
#     authselect's with-fingerprint; your password keeps working as a fallback
# Undo:
#   sudo authselect disable-feature with-fingerprint
#   sudo systemctl disable aurora-sep.service
#   sudo grubby --set-default /boot/vmlinuz-<previous kernel>
set -euo pipefail
. "$(dirname "$0")/../config.sh"
KVER="$(kernel_release)"
sudo test -f "/boot/vmlinuz-$KVER" || { echo "/boot/vmlinuz-$KVER not installed" >&2; exit 1; }

echo "==> [1/4] default kernel"
sudo grubby --set-default "/boot/vmlinuz-$KVER"
sudo grubby --default-kernel

echo "==> [2/4] enable aurora-sep.service"
sudo systemctl enable aurora-sep.service

echo "==> [3/4] fprintd ordering"
sudo tee /etc/systemd/system/fprintd.service.d/aurora.conf >/dev/null <<EOF
[Unit]
After=aurora-sep.service
Wants=aurora-sep.service

[Service]
Environment=LD_LIBRARY_PATH=$FPRINT_PREFIX/lib
DeviceAllow=/dev/sep-bio rw
EOF
sudo systemctl daemon-reload

echo "==> [4/4] PAM fingerprint auth"
sudo authselect enable-feature with-fingerprint
authselect current

echo
echo "Done. Test in a NEW terminal (keep this one open): sudo -k; sudo true"
echo "It should ask for your fingerprint; Ctrl-C there falls back to the password."
