#!/usr/bin/env bash
# Install the updater: a dnf5 post-transaction hook (via libdnf5-plugin-actions)
# and the aurora-sep-update / fairydust-sep-update commands. Re-run after changing anything in updater/.
#
# Hook (after transactions touching kernel*, libfprint, fprintd, m1n1*,
# uboot-images-armv8): keeps m1n1 on the -sep kernel's devicetrees, rebuilds
# the private libfprint when Fedora's version changes, and prints notices
# (default kernel isn't -sep, Fedora's m1n1 moved past the patched one,
# aurora's driver has new commits). It never loads the SEP driver.
set -euo pipefail
. "$(dirname "$0")/../config.sh"
U="$TOOLS_DIR/updater"

sudo dnf install -y libdnf5-plugin-actions

sudo install -Dm755 "$U/aurora-sep-dnf-hook"        /usr/local/sbin/aurora-sep-dnf-hook
sudo install -Dm755 "$U/aurora-sep-build-libfprint" /usr/local/bin/aurora-sep-build-libfprint
sudo install -Dm755 "$U/aurora-sep-update"          /usr/local/bin/aurora-sep-update
sudo install -Dm755 "$U/fairydust-sep-update"       /usr/local/bin/fairydust-sep-update
sudo install -Dm755 "$U/port-aurora-sep.py"         /usr/local/lib/aurora-sep/port-aurora-sep.py
sudo install -d /usr/local/lib/aurora-sep/patches
sudo rm -f /usr/local/lib/aurora-sep/patches/*
sudo install -m644 "$TOOLS_DIR"/patches/*.patch /usr/local/lib/aurora-sep/patches/
sudo install -Dm644 "$U/aurora-sep.actions"         /etc/dnf/libdnf5-plugins/actions.d/aurora-sep.actions

# updater.conf: fill in this user's paths
sudo install -d /etc/aurora-sep
sed -e "s|@BUILD_USER@|$USER|" -e "s|@KTREE@|$KTREE|" -e "s|@AURORA_REF@|$AURORA_REF|" \
    -e "s|@TOOLS_DIR@|$TOOLS_DIR|" -e "s|@LOCALVERSION@|$LOCALVERSION|" \
    -e "s|@M1N1_SRC@|$M1N1_SRC|" -e "s|@M1N1_DEST@|$M1N1_DEST|" -e "s|@FPRINT_PREFIX@|$FPRINT_PREFIX|" \
    -e "s|@KERNEL_BRANCH@|$KERNEL_BRANCH|" -e "s|@UPSTREAM_REMOTE@|$UPSTREAM_REMOTE|" -e "s|@UPSTREAM_BRANCH@|$UPSTREAM_BRANCH|" \
    "$U/updater.conf.in" | sudo tee /etc/aurora-sep/updater.conf >/dev/null

sudo restorecon -R /usr/local/sbin /usr/local/bin /usr/local/lib/aurora-sep /etc/aurora-sep \
    /etc/dnf/libdnf5-plugins/actions.d || true
grep -q '^enabled *= *1' /etc/dnf/libdnf5-plugins/actions.conf \
    || echo "!! check /etc/dnf/libdnf5-plugins/actions.conf has enabled=1"
echo "Updater installed. Settings: /etc/aurora-sep/updater.conf; log: /var/log/aurora-sep-updater.log"
