#!/usr/bin/env bash
# Build the kernel, modules and DTBs as <version>$LOCALVERSION (7.3.8-fairydust-sep).
# Uses the tree's .config; if there is none, starts from config/kernel.config
# (the config this setup was tested with: GCC, Rust on, CONFIG_APPLE_SEP=m).
set -euo pipefail
. "$(dirname "$0")/../config.sh"
cd "$KTREE"

if [[ ! -f .config ]]; then
    echo "==> no .config: using $TOOLS_DIR/config/kernel.config"
    cp "$TOOLS_DIR/config/kernel.config" .config
fi
make LOCALVERSION="$LOCALVERSION" olddefconfig
grep -q '^CONFIG_APPLE_SEP=m' .config || { echo "CONFIG_APPLE_SEP=m missing from .config" >&2; exit 1; }
grep -q '^CONFIG_SPI_APPLE=[ym]' .config || { echo "CONFIG_SPI_APPLE missing from .config" >&2; exit 1; }

LOG="$HOME/.cache/aurora-sep-build.log"; mkdir -p "$(dirname "$LOG")"
echo "==> building $(kernel_release) (log: $LOG)"
if ! make LOCALVERSION="$LOCALVERSION" -j"$(nproc)" >"$LOG" 2>&1; then
    echo "!! build failed; first errors:" >&2
    grep -m20 -B2 -A8 -E '(^|\s)error[:\[]' "$LOG" >&2 || tail -30 "$LOG" >&2
    exit 1
fi
ls -l arch/arm64/boot/vmlinuz.efi drivers/soc/apple/apple-sep.ko drivers/spi/spi-apple.ko
echo "Built $(kernel_release). Next: setup/02-install-kernel.sh"
