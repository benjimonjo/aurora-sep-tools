#!/usr/bin/env bash
# Fetch everything the other steps build from. Safe to re-run: existing
# checkouts are only fetched, never reset.
#  - kernel: $KERNEL_REPO @ $KERNEL_BRANCH -> $KTREE, plus an "aurora" remote
#    for the upstream SEP driver, its userspace tools and the libfprint patch
#  - m1n1:   $M1N1_REPO @ $M1N1_BRANCH -> $M1N1_SRC
set -euo pipefail
. "$(dirname "$0")/../config.sh"

if [[ -d "$KTREE/.git" ]]; then
    echo "==> kernel tree exists: $KTREE"
else
    echo "==> cloning kernel ($KERNEL_BRANCH) -> $KTREE (blob-less, still large)"
    # the fork is "fork"; "origin" is Asahi (fairydust upstream), as the updater expects
    git clone --filter=blob:none -o fork --branch "$KERNEL_BRANCH" "$KERNEL_REPO" "$KTREE"
fi
git -C "$KTREE" remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1 \
    || git -C "$KTREE" remote add "$UPSTREAM_REMOTE" "$ASAHI_REPO"
git -C "$KTREE" fetch --filter=blob:none "$UPSTREAM_REMOTE" "$UPSTREAM_BRANCH"
# fairydust is force-pushed upstream: remember which commit this branch sits on
if ! git -C "$KTREE" rev-parse -q --verify refs/tags/fairydust-sep/base >/dev/null; then
    git -C "$KTREE" tag fairydust-sep/base "$(cat "$TOOLS_DIR/config/fairydust-base")"
fi
git -C "$KTREE" remote get-url aurora >/dev/null 2>&1 \
    || git -C "$KTREE" remote add aurora "$AURORA_REPO"
git -C "$KTREE" fetch --filter=blob:none aurora "${AURORA_REF#aurora/}"

if [[ -d "$M1N1_SRC/.git" ]]; then
    echo "==> m1n1 tree exists: $M1N1_SRC"
else
    echo "==> cloning m1n1 ($M1N1_BRANCH) -> $M1N1_SRC"
    mkdir -p "$(dirname "$M1N1_SRC")"
    git clone --branch "$M1N1_BRANCH" "$M1N1_REPO" "$M1N1_SRC"
fi
# (the "artwork" submodule isn't needed: the build uses the bundled logos)

echo "Sources ready. Next: setup/01-build-kernel.sh"
