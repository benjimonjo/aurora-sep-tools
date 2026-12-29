#!/usr/bin/env bash
# Development helper: install the freshly built apple-sep.ko into the running
# -sep kernel and load it WITHOUT xART writes, then show the driver's log.
#
# The SEP shared-memory registration is one-shot per boot: once the driver has
# attached (or failed after registering), reboot before loading it again.
# Only reload without a reboot if it failed before attaching (e.g. xART open).
set -euo pipefail
. "$(dirname "$0")/../config.sh"
cd "$KTREE"
KVER="$(uname -r)"
[[ "$KVER" == *"$LOCALVERSION" ]] || { echo "not running the $LOCALVERSION kernel ($KVER)" >&2; exit 1; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cp drivers/soc/apple/apple-sep.ko "$TMP/apple-sep.ko"
strip --strip-debug "$TMP/apple-sep.ko"
# CONFIG_MODULE_SIG_KEY is empty in this config: modules are installed unsigned.
sudo install -m644 "$TMP/apple-sep.ko" "/usr/lib/modules/$KVER/kernel/drivers/soc/apple/apple-sep.ko"
sudo depmod -a "$KVER"
if lsmod | grep -q '^apple_sep'; then sudo rmmod apple_sep; fi
MARK="$(date +%s)"
sudo modprobe apple_sep || true
sleep 3
sudo dmesg --since "@$MARK" 2>/dev/null | grep -i -E 'sep|mesa|xart' \
    || sudo dmesg | grep -i -E 'apple_sep|mesa|xart' | tail -20
