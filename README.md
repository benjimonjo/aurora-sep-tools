# aurora-sep-tools

Touch ID on **Fedora Asahi Remix** (MacBook Air M2, J413) by porting the
[aurora-silicon](https://github.com/aurora-silicon) Secure Enclave (SEP)
driver onto Asahi's `fairydust` kernel.

Tested on J413 / T8112, Fedora 45, macOS 27.3 (7.3.8 on 2026-12-29, 7.3.10 on
2026-12-30):
fingerprint enrol, match, match again after a reboot (identity restored from
the saved Catacombs), plus PAM for sudo/login/lock screen.

> **This is unofficial and touches shared Secure Enclave state.** The driver
> writes to the xART gigalocker in the iBoot system container, which macOS also
> uses. `04-install-userspace.sh` takes a verified backup of that partition
> first. Avoid macOS updates while testing, and don't loop enrol/reprovision:
> the SEP keeps anti-replay state.

## Pieces

| Piece | Where | What |
|---|---|---|
| Kernel | [benjimonjo/linux `fairydust-sep-touchid`](https://github.com/benjimonjo/linux/tree/fairydust-sep-touchid) | fairydust 7.3.10 + aurora SEP driver (ported), runtime trusted-key sources, `spi-apple` hardware CS timing, J413 SPI2/Mesa/`sep` alias DT. The tested 7.3.8 build stays on `fairydust-sep-touchid-7.3.8` |
| m1n1 stage 2 | [benjimonjo/m1n1 `fedora-2.0.1-sep`](https://github.com/benjimonjo/m1n1/tree/fedora-2.0.1-sep) | v2.0.1 + don't touch the SEP on M2+ (keeps iBoot's warm registration), forward `apfs-preboot-uuid` |
| libfprint | built locally | Fedora's libfprint version + aurora's `apple-sep` patch, in `/opt/aurora-sep` |
| this repo | | setup scripts, SELinux module, dnf updater |

## Layout

```
config.sh                  shared paths/settings (all overridable from the env)
config/kernel.config       kernel config used for the tested build
setup/00-get-sources.sh    clone kernel + m1n1 branches, add the aurora remote
setup/01-build-kernel.sh   build <ver>-fairydust-sep
setup/02-install-kernel.sh install next to existing kernels, boot it once
setup/03-install-m1n1.sh   build + install the patched m1n1 stage 2 (backs up the old one)
setup/04-install-userspace.sh  libfprint, iBoot backup, Mesa calibration,
                           aurora-sep.service (disabled), fprintd drop-in, SELinux
setup/05-install-updater.sh    dnf5 hook + aurora-sep-update
setup/06-finalize.sh       default kernel, enable service, PAM fingerprint
setup/boot-once.sh         boot the built -sep kernel once (--reboot to reboot now)
updater/                   dnf hook, aurora-sep-update, port script, libfprint builder
patches/                   our fixes re-applied on top of aurora's driver files
selinux/aurora_sepbio.cil  labels /dev/sep-bio + driver state files for fprintd
dev/                       module reload / boot diagnostics helpers
```

## Install

Run as your normal user; scripts use `sudo` where needed.

```bash
setup/00-get-sources.sh
setup/01-build-kernel.sh
setup/02-install-kernel.sh
setup/03-install-m1n1.sh
setup/04-install-userspace.sh
setup/05-install-updater.sh
```

Reboot (the `-sep` kernel boots once), then check without writes:

```bash
uname -r; cat /proc/device-tree/chosen/apfs-preboot-uuid; echo
sudo modprobe apple_sep && sleep 5 && sudo dmesg | grep -i -E 'apple_sep|mesa|xart'
```

Expect endpoint discovery, `/dev/sep-bio`, and `CS timing 20 ns programmed in
hardware`. The SEP registration is one-shot per boot, so reboot (into the
`-sep` kernel again) before the real test:

## Test

```bash
setup/boot-once.sh --reboot
# after boot: load the driver with xART writes, provision the keybag
sudo systemctl start aurora-sep.service && fprintd-list "$USER"
fprintd-enroll        # ~17 touches, until "enroll-completed"
fprintd-verify
```

Reboot once more (`setup/boot-once.sh --reboot`), start the service and
`fprintd-verify` again. `dmesg` should show `identity count 1 after Catacomb
restore`. Only then:

```bash
setup/06-finalize.sh
```

## Updates

- **dnf hook** (after kernel/libfprint/fprintd/m1n1/u-boot transactions):
  keeps `/boot/dtb` and m1n1 on the `-sep` kernel's devicetrees, rebuilds the
  private libfprint when Fedora's changes, and warns when the default kernel
  isn't `-sep`, Fedora's m1n1 moved past 2.0.1, or aurora / fairydust have
  new commits.
  Log: `/var/log/aurora-sep-updater.log`; settings: `/etc/aurora-sep/updater.conf`.
- **`fairydust-sep-update [--install] [--push] [--force]`**: when Asahi updates
  (force-pushes) `fairydust`, rebase our commits onto it and build
  `<new version>-fairydust-sep`. The base is kept in the local tag
  `fairydust-sep/base` (and `config/fairydust-base` for fresh clones); the
  previous branch is tagged `fairydust-sep/<old version>` before rebasing.
  `--install` installs it (boots once; test Touch ID, then `06-finalize.sh`),
  `--push` publishes the branch to your fork and keeps the old version there as
  `fairydust-sep-touchid-<old version>`. On a conflict or build failure it
  stops and prints how to fix or go back.
- **`aurora-sep-update [--install]`**: fetch aurora's driver, re-port it
  (`updater/port-aurora-sep.py` + `patches/`), commit it on the kernel branch,
  rebuild, optionally install. Aurora changes to the DT, `spi-apple`, trusted
  keys or Kconfig are listed for manual review.

## What had to change vs. aurora (and why)

| Symptom | Fix |
|---|---|
| Rust build errors | 7.3 API: module params, `workqueue::system_percpu`, `dma_data_direction` path, `Coherent::dma_address`, `platform::Driver::Data` |
| Kconfig recursive dependency | `APPLE_SEP` depends on `RUST_APPLE_MAILBOX` instead of selecting it |
| `xART ... unavailable: ENODEV` (really ENOENT) | `store_shim`: resolve paths from PID 1's root; kernel threads still see the initramfs (`patches/0001`) |
| Oops in `register_trusted_key_source` | `migratable` was `__ro_after_init` in fairydust |
| `0 messages received but no endpoint advertised` | m1n1 stage 2 must not touch the SEP on M2 (aurora m1n1 `e057cd2`) |
| `/chosen/apfs-preboot-uuid is unavailable` | m1n1 forwards it (aurora m1n1 `c6498e6`) |
| fprintd: `Permission denied` on `/dev/sep-bio` / state files | SELinux module `aurora_sepbio` |
| `chip-select timing not reaching hardware` | aurora's `spi-apple` CS timing patch |
| 8 GB modules / 250 MB initramfs | install with `INSTALL_MOD_STRIP=1` |

## Recovery

- **Linux won't boot after the m1n1 change:** in macOS, `diskutil mount disk0s4`
  (the Linux ESP), copy `m1n1/boot.bin.old` (or `~/m1n1-backup/boot.bin.*`)
  over `m1n1/boot.bin`.
- **Back to Fedora's m1n1:** `sudo cp /etc/sysconfig/update-m1n1.fedora-orig /etc/sysconfig/update-m1n1 && sudo update-m1n1`
- **Turn Touch ID off:** see the undo lines at the top of `setup/06-finalize.sh`.
- **iBoot system container backup:** `~/sep-backup/*.img.zst` (+ `.sha256`).

## Credits

The SEP driver, its userspace tools, the libfprint patch, the `spi-apple`
CS timing and the m1n1 SEP changes are aurora-silicon's work; Asahi Linux for
the kernel and m1n1. Kernel and m1n1 changes are under their projects'
licenses (GPL-2.0 / MIT); `patches/` is derived from GPL-2.0 kernel code.
