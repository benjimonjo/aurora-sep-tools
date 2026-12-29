# Shared settings for the aurora-sep-tools scripts. Sourced, not run.
# Every value can be overridden from the environment, e.g.
#   KTREE=/data/linux ./setup/01-build-kernel.sh

TOOLS_DIR="${TOOLS_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

# Kernel: Asahi fairydust + the SEP/Touch ID port
KTREE="${KTREE:-$HOME/linux-fairydust}"
KERNEL_REPO="${KERNEL_REPO:-https://github.com/benjimonjo/linux.git}"
KERNEL_BRANCH="${KERNEL_BRANCH:-fairydust-sep-touchid}"
LOCALVERSION="${LOCALVERSION:--sep}"          # kernel release: <ver>-fairydust-sep
UPSTREAM_REMOTE="${UPSTREAM_REMOTE:-origin}"   # AsahiLinux/linux in $KTREE
ASAHI_REPO="${ASAHI_REPO:-https://github.com/AsahiLinux/linux.git}"
UPSTREAM_BRANCH="${UPSTREAM_BRANCH:-fairydust}"

# Upstream SEP driver, its userspace tools and libfprint patch
AURORA_REPO="${AURORA_REPO:-https://github.com/aurora-silicon/linux.git}"
AURORA_REF="${AURORA_REF:-aurora/feat/sep}"

# m1n1 stage 2: v2.0.1 + the SEP warm-registration / apfs-preboot-uuid changes
M1N1_SRC="${M1N1_SRC:-$HOME/src/m1n1-aurora}"
M1N1_REPO="${M1N1_REPO:-https://github.com/benjimonjo/m1n1.git}"
M1N1_BRANCH="${M1N1_BRANCH:-fedora-2.0.1-sep}"
M1N1_DEST="${M1N1_DEST:-/usr/local/lib/m1n1-sep}"

# Userspace
SRC_DIR="${SRC_DIR:-$HOME/src}"             # libfprint checkouts land here
FPRINT_PREFIX="${FPRINT_PREFIX:-/opt/aurora-sep}"
BOARD="${BOARD:-j413}"                      # mesacal-<board>.bin, as in the DT
SEP_BACKUP_DIR="${SEP_BACKUP_DIR:-$HOME/sep-backup}"
M1N1_BACKUP_DIR="${M1N1_BACKUP_DIR:-$HOME/m1n1-backup}"

kernel_release() { make -s -C "$KTREE" LOCALVERSION="$LOCALVERSION" kernelrelease; }
