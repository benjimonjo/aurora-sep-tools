#!/usr/bin/env bash
# Userspace pieces for the SEP/Touch ID port. Nothing here talks to the SEP.
#
#  1. dnf: libfprint build deps, keyutils, zstd
#  2. libfprint (Fedora's version) + aurora's apple-sep patch, installed
#     privately to $FPRINT_PREFIX; Fedora's libfprint stays untouched
#  3. read-only, checksum-verified backup of the iBootSystemContainer
#     partition (its xART gigalocker is shared with macOS) -> $SEP_BACKUP_DIR
#  4. this Mac's Mesa calibration (read-only extract) ->
#     /usr/lib/firmware/apple/mesacal-$BOARD.bin (+ mesa_calibration.bin link)
#  5. aurora-sep-load + aurora-sep.service, installed but NOT enabled
#  6. fprintd drop-in (private libfprint, /dev/sep-bio) WITHOUT a dependency
#     on aurora-sep.service, so nothing loads the SEP driver with writes
#     until you start it yourself (06-finalize.sh adds the dependency)
#  7. SELinux module aurora_sepbio: labels /dev/sep-bio and the driver's
#     /var/lib state files so fprintd (and only fprintd) can use them
set -euo pipefail
. "$(dirname "$0")/../config.sh"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
aurora_file() { git -C "$KTREE" show "$AURORA_REF:tools/aurora-sep/$1"; }

echo "==> [1/7] Build dependencies"
sudo dnf install -y meson ninja-build gcc libgusb-devel libgudev-devel pixman-devel \
    cairo-devel openssl-devel glib2-devel keyutils zstd

echo "==> [2/7] libfprint + aurora patch -> $FPRINT_PREFIX"
LFP_VER="$(rpm -q --qf '%{VERSION}' libfprint)"
BDIR="$("$TOOLS_DIR/updater/aurora-sep-build-libfprint" "$LFP_VER" "$KTREE" "$AURORA_REF")"
sudo ninja -C "$BDIR" install
echo "$LFP_VER" | sudo tee "$FPRINT_PREFIX/VERSION" >/dev/null
ls -l "$FPRINT_PREFIX/lib/libfprint-2.so.2"

echo "==> [3/7] Read-only backup of iBootSystemContainer"
PART="$(readlink -f /dev/disk/by-partlabel/iBootSystemContainer)"
mkdir -p "$SEP_BACKUP_DIR"; chmod 700 "$SEP_BACKUP_DIR"
IMG="$SEP_BACKUP_DIR/iboot-system-container-$(date +%F-%H%M%S).img.zst"
sudo sh -c "dd if='$PART' bs=4M status=progress iflag=direct | zstd -q -T0 -o '$IMG'"
sudo chown "$(id -u):$(id -g)" "$IMG"; chmod 600 "$IMG"
zstd -t -q "$IMG"
RAW_SHA="$(sudo sha256sum "$PART" | cut -d' ' -f1)"
IMG_SHA="$(zstd -dc "$IMG" | sha256sum | cut -d' ' -f1)"
[[ "$RAW_SHA" == "$IMG_SHA" ]] || { echo "backup hash mismatch!" >&2; exit 1; }
echo "$RAW_SHA  $PART" > "$IMG.sha256"
echo "    backup OK: $IMG"

echo "==> [4/7] Mesa calibration (read-only extract)"
aurora_file extract-mesa-calibration.py > "$TMP/extract-mesa-calibration.py"
sudo python3 -I "$TMP/extract-mesa-calibration.py" -o "$TMP/mesacal.bin"
sudo install -Dm600 "$TMP/mesacal.bin" "/usr/lib/firmware/apple/mesacal-$BOARD.bin"
sudo rm -f "$TMP/mesacal.bin"
# the driver's built-in default name, used if the DT name isn't found
sudo ln -sf "mesacal-$BOARD.bin" /usr/lib/firmware/apple/mesa_calibration.bin
sudo ls -l "/usr/lib/firmware/apple/mesacal-$BOARD.bin"

echo "==> [5/7] aurora-sep loader + service (installed, NOT enabled)"
aurora_file load-driver        > "$TMP/load-driver"
aurora_file aurora-sep.service > "$TMP/aurora-sep.service"
sudo install -Dm755 "$TMP/load-driver"        /usr/local/sbin/aurora-sep-load
sudo install -Dm644 "$TMP/aurora-sep.service" /etc/systemd/system/aurora-sep.service
sudo restorecon /usr/local/sbin/aurora-sep-load /etc/systemd/system/aurora-sep.service || true

echo "==> [6/7] fprintd drop-in"
DROPIN=/etc/systemd/system/fprintd.service.d/aurora.conf
if sudo grep -q '^Wants=aurora-sep.service' "$DROPIN" 2>/dev/null; then
    echo "    already finalized ($DROPIN), leaving it"
else
    cat > "$TMP/aurora.conf" <<EOF
[Service]
Environment=LD_LIBRARY_PATH=$FPRINT_PREFIX/lib
DeviceAllow=/dev/sep-bio rw
EOF
    sudo install -Dm644 "$TMP/aurora.conf" "$DROPIN"
fi
sudo systemctl daemon-reload

echo "==> [7/7] SELinux module aurora_sepbio"
sudo semodule -i "$TOOLS_DIR/selinux/aurora_sepbio.cil"
[[ -e /dev/sep-bio ]] && sudo restorecon -v /dev/sep-bio
sudo sh -c 'restorecon -v /var/lib/aurora-sep-*.bin /var/lib/apple-sep-catacomb-*.bin 2>/dev/null' || true

echo
echo "Done; nothing has touched the SEP. Next: setup/05-install-updater.sh"
