#!/usr/bin/env bash
# Development helper: collect why GRUB didn't boot the -sep kernel. Read-only.
# Writes ~/.cache/aurora-sep-boot-diag.txt (contains machine-specific IDs;
# don't commit it).
. "$(dirname "$0")/../config.sh"
OUT="$HOME/.cache/aurora-sep-boot-diag.txt"
mkdir -p "$(dirname "$OUT")"
{
echo "== uname: $(uname -r)"
echo "== entries"; sudo ls -la /boot/loader/entries/
echo "== $LOCALVERSION entry"; sudo sh -c "cat /boot/loader/entries/*$LOCALVERSION.conf"
echo "== grubenv"; sudo grub2-editenv list
echo "== default"; sudo grubby --default-kernel; sudo grubby --default-index
echo "== grubby titles"; sudo grubby --info=ALL | grep -E '^(index|kernel|title|id)='
echo "== /etc/default/grub"; cat /etc/default/grub
echo "== df"; df -h /boot /boot/efi
echo "== this boot"; journalctl -b 0 -o cat --no-pager | grep -m2 -i 'command line'
echo "== /boot/dtb -> $(readlink /boot/dtb)"
} > "$OUT" 2>&1
echo "wrote $OUT"
