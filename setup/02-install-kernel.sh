#!/usr/bin/env bash
# Install the built kernel next to the existing ones.
#
# - Modules are installed stripped (unstripped they're ~8 GB and the
#   initramfs ~250 MB); DTBs go to /usr/lib/modules/<kver>/dtb, where
#   update-m1n1 finds them.
# - `make install` runs the kernel-install hooks: /boot image + initramfs,
#   /boot/dtb -> this kernel, update-m1n1, boot entry.
#   m1n1 carries ONE devicetree set for every kernel, so all kernels boot with
#   this DT afterwards (the SPI2/Mesa/SEP nodes stay off until apple_sep loads).
# - The default boot entry is kept as it was. If the new kernel isn't already
#   the default, it is booted once via grub2-reboot: if it misbehaves, a plain
#   reboot gets you back. (setup/06-finalize.sh makes it the default.)
set -euo pipefail
. "$(dirname "$0")/../config.sh"
cd "$KTREE"

KVER="$(kernel_release)"
[[ "$KVER" == *"$LOCALVERSION" ]] || { echo "unexpected kernelrelease: $KVER" >&2; exit 1; }
[[ -f arch/arm64/boot/vmlinuz.efi && -f drivers/soc/apple/apple-sep.ko ]] || {
    echo "build output missing; run setup/01-build-kernel.sh" >&2; exit 1; }

OLD_DEFAULT="$(sudo grubby --default-kernel)"
echo "==> Kernel: $KVER   (current default: $OLD_DEFAULT)"
echo "==> /boot before:"; df -h /boot | tail -1

sudo make LOCALVERSION="$LOCALVERSION" INSTALL_MOD_STRIP=1 modules_install
sudo make LOCALVERSION="$LOCALVERSION" dtbs_install INSTALL_DTBS_PATH="/usr/lib/modules/$KVER/dtb"
sudo make LOCALVERSION="$LOCALVERSION" install

echo "==> Keeping default boot entry: $OLD_DEFAULT"
sudo grubby --set-default "$OLD_DEFAULT" >/dev/null

if [[ "$OLD_DEFAULT" != "/boot/vmlinuz-$KVER" ]]; then
    # /boot/loader/entries is root-only: test with sudo.
    ENTRY="$(cat /etc/machine-id)-$KVER"
    if sudo test -f "/boot/loader/entries/$ENTRY.conf"; then
        sudo grub2-reboot "$ENTRY"
        sudo grub2-editenv list | grep -q "^next_entry=$ENTRY$" \
            || { echo "!! grub2-reboot did not set next_entry" >&2; exit 1; }
        echo "==> Next boot (once only): $KVER"
    else
        echo "!! No boot entry $ENTRY; pick $KVER in the GRUB menu (hold a key at boot)."
    fi
fi

echo "==> /boot after:"; df -h /boot | tail -1
sudo ls -l "/boot/vmlinuz-$KVER" "/boot/initramfs-$KVER.img"
echo "/boot/dtb -> $(readlink /boot/dtb)"
echo "Reboot when ready, then check: uname -r"
