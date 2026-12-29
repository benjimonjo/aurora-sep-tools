#!/usr/bin/env bash
# Build and install the patched m1n1 stage 2: v2.0.1 (Fedora's version) plus
# two aurora-silicon changes, from $M1N1_REPO @ $M1N1_BRANCH:
#  - e057cd2: on M2 and later, leave the SEP alone (no sep_init, RNG seed from
#    the ADT) so iBoot's warm registration survives. Without it the SEP driver
#    logs "0 messages received but no endpoint advertised".
#  - c6498e6: forward apfs-preboot-uuid from the ADT to /chosen (xART identity).
#
# The binary goes to $M1N1_DEST/m1n1.bin and /etc/sysconfig/update-m1n1 points
# at it, so every kernel install keeps using it. Fedora's m1n1 package stays.
#
# Recovery if Linux stops booting: update-m1n1 keeps the previous stage 2 as
# m1n1/boot.bin.old on the Linux ESP, and a copy goes to $M1N1_BACKUP_DIR.
# From macOS: `diskutil mount disk0s4` (the Linux ESP), copy boot.bin.old (or
# the backup) over m1n1/boot.bin, reboot.
set -euo pipefail
. "$(dirname "$0")/../config.sh"
CONF=/etc/sysconfig/update-m1n1

echo "==> [1/5] Rust bare-metal target for m1n1"
sudo dnf install -y rust-std-static-aarch64-unknown-none-softfloat

echo "==> [2/5] Build"
cd "$M1N1_SRC"
[[ "$(git branch --show-current)" == "$M1N1_BRANCH" ]] || { echo "m1n1 tree not on $M1N1_BRANCH" >&2; exit 1; }
make RELEASE=1 -j"$(nproc)"
# grep the file directly: `strings | grep -q` trips pipefail (SIGPIPE)
grep -a -c 'Preserving iBoot warm registration' build/m1n1.bin >/dev/null \
    || { echo "built m1n1 lacks the SEP change?!" >&2; exit 1; }

echo "==> [3/5] Back up current stage 2"
mkdir -p "$M1N1_BACKUP_DIR"
STAMP="$(date +%F-%H%M%S)"
if sudo test -f /boot/efi/m1n1/boot.bin; then
    sudo cp /boot/efi/m1n1/boot.bin "$M1N1_BACKUP_DIR/boot.bin.$STAMP"
else
    TMPM="$(mktemp -d)"; trap 'sudo umount "$TMPM" 2>/dev/null || true; rmdir "$TMPM"' EXIT
    sudo mount "$(findmnt -no SOURCE /boot/efi)" "$TMPM"
    sudo cp "$TMPM/m1n1/boot.bin" "$M1N1_BACKUP_DIR/boot.bin.$STAMP"
    sudo umount "$TMPM"
fi
sudo chown -R "$(id -u):$(id -g)" "$M1N1_BACKUP_DIR"
ls -l "$M1N1_BACKUP_DIR"

echo "==> [4/5] Install patched m1n1 and point update-m1n1 at it"
sudo install -Dm644 build/m1n1.bin "$M1N1_DEST/m1n1.bin"
git rev-parse HEAD | sudo tee "$M1N1_DEST/m1n1.commit" >/dev/null
sudo cp -n "$CONF" "$CONF.fedora-orig" || true
sudo sed -i "s|^M1N1=.*|M1N1=\"$M1N1_DEST/m1n1.bin\"|" "$CONF"
grep '^M1N1=' "$CONF"

echo "==> [5/5] update-m1n1"
sudo /usr/bin/update-m1n1
echo
echo "Done. After the next boot: cat /proc/device-tree/chosen/apfs-preboot-uuid"
echo "To go back to Fedora's m1n1: sudo cp $CONF.fedora-orig $CONF && sudo update-m1n1"
