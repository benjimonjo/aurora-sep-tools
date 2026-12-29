#!/usr/bin/env python3
"""Re-port the aurora-silicon SEP/Touch ID driver onto the fairydust tree.

Copies drivers/soc/apple/* (SEP files) and include/linux/apple-sep-fv.h from
the aurora ref into the working tree, syncs the apple-sep object list in the
Makefile, and re-applies the Rust API fixups needed for fairydust 7.3.x.
Kconfig, device tree and trusted-keys changes are left as they are in the tree.

Idempotent: running it twice against the same aurora ref changes nothing.

usage: port-aurora-sep.py [--tree ~/linux-fairydust] [--ref aurora/feat/sep]
"""
import argparse, os, re, subprocess, sys

# Files fairydust itself ships in drivers/soc/apple: never overwritten,
# except sep.rs (aurora's full driver replaces Asahi's stub).
FAIRYDUST_OWNED = {
    "Kconfig", "Makefile", "aop.rs", "apple-pmgr-misc.c", "dockchannel.c",
    "mailbox.c", "pmp.rs", "rtkit-crashlog.c", "rtkit-helper.c",
    "rtkit-internal.h", "rtkit.c", "sart.c", "tunable.c",
}


def git(tree, *args):
    return subprocess.run(["git", "-C", tree, *args], check=True,
                          capture_output=True, text=True).stdout


def fixup_rust(src: str, name: str) -> str:
    # module params return values, not references, on 7.3
    src = re.sub(r"\*((?:crate::)?module_parameters::\w+\.value\(\))", r"\1", src)
    # workqueue::system() was renamed
    src = src.replace("workqueue::system()", "workqueue::system_percpu()")
    # bindgen now emits enum modules
    src = re.sub(r"bindings::dma_data_direction_(DMA_\w+)",
                 r"bindings::dma_data_direction::\1", src)
    # Coherent::dma_handle -> dma_address
    src = src.replace(".dma_handle()", ".dma_address()")
    if name == "sep.rs":
        src = src.replace(
            '''const OF_TABLE: kernel::device_id::IdArray<of::DeviceId, (), 1> =
    kernel::device_id::IdArray::new([(of::DeviceId::new(c"apple,sep"), ())]);''',
            '''kernel::of_device_table!(OF_TABLE, (), [(of::DeviceId::new(c"apple,sep"), ())]);''')
        src = re.sub(
            r'''impl platform::Driver for SepDriver \{
    type IdInfo = \(\);

    const OF_ID_TABLE: Option<of::IdTable<\(\)>> = Some\(&OF_TABLE\);

    fn probe\(
        pdev: &platform::Device<device::Core>,
        _info: Option<&\(\)>,
    \) -> impl PinInit<Self, Error> \{
        let dev: &device::Device<device::Core> = pdev.as_ref\(\);''',
            '''impl platform::Driver for SepDriver {
    type IdInfo = ();
    type Data<'bound> = SepDriver;

    const OF_ID_TABLE: Option<of::IdTable<()>> = Some(&OF_TABLE);

    fn probe<'bound>(
        pdev: &'bound platform::Device<device::Core<'_>>,
        _info: Option<&'bound Self::IdInfo>,
    ) -> impl PinInit<Self::Data<'bound>, Error> + 'bound {
        let dev: &device::Device<device::Core<'_>> = pdev.as_ref();''',
            src)
        if "type Data<'bound> = SepDriver;" not in src:
            print("WARNING: SepDriver probe() signature not recognised; "
                  "fix it by hand (see platform::Driver in rust/kernel/platform.rs)",
                  file=sys.stderr)
    return src


_here = os.path.dirname(os.path.realpath(__file__))
PATCH_DIR = next((d for d in (os.path.join(_here, "..", "patches"),   # repo: updater/../patches
                              os.path.join(_here, "patches"),         # installed: /usr/local/lib/aurora-sep/patches
                              "/usr/local/lib/aurora-sep/patches")
                  if os.path.isdir(d)), "")


def apply_local_patches(full: str, data: str) -> str:
    """Apply our own fixes (patches/*.patch whose target is `full`) on top of
    aurora's version of the file, in memory."""
    if not PATCH_DIR:
        return data
    import tempfile
    for p in sorted(os.listdir(PATCH_DIR)):
        if not p.endswith(".patch"):
            continue
        pp = os.path.join(PATCH_DIR, p)
        if f"+++ b/{full}\n" not in open(pp).read():
            continue
        with tempfile.TemporaryDirectory() as td:
            src, out = os.path.join(td, "in"), os.path.join(td, "out")
            open(src, "w").write(data)
            r = subprocess.run(["patch", "-s", "-o", out, src, pp],
                               capture_output=True, text=True)
            if r.returncode != 0:
                print(f"WARNING: {p} no longer applies to {full}; "
                      f"re-check the fix by hand:\n{r.stdout}{r.stderr}", file=sys.stderr)
                continue
            data = open(out).read()
    return data


def sync_makefile(tree, ref):
    path = os.path.join(tree, "drivers/soc/apple/Makefile")
    ours = open(path).read()
    theirs = git(tree, "show", f"{ref}:drivers/soc/apple/Makefile")
    pat = re.compile(r"apple-sep-y\s*:=.*?(?:\n(?!\t)|\Z)", re.S)
    m_t, m_o = pat.search(theirs), pat.search(ours)
    if not (m_t and m_o):
        print("WARNING: apple-sep-y list not found; Makefile left alone", file=sys.stderr)
        return False
    new = ours[:m_o.start()] + m_t.group(0) + ours[m_o.end():]
    if new != ours:
        open(path, "w").write(new)
        return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tree", default=os.path.expanduser("~/linux-fairydust"))
    ap.add_argument("--ref", default="aurora/feat/sep")
    a = ap.parse_args()

    names = git(a.tree, "ls-tree", "--name-only", a.ref, "drivers/soc/apple/").split()
    changed = []
    for full in names:
        base = os.path.basename(full)
        if base in FAIRYDUST_OWNED:
            continue
        data = git(a.tree, "show", f"{a.ref}:{full}")
        if base.endswith(".rs"):
            data = fixup_rust(data, base)
        data = apply_local_patches(full, data)
        dst = os.path.join(a.tree, full)
        old = open(dst).read() if os.path.exists(dst) else None
        if old != data:
            open(dst, "w").write(data)
            changed.append(full)

    hdr = "include/linux/apple-sep-fv.h"
    data = git(a.tree, "show", f"{a.ref}:{hdr}")
    dst = os.path.join(a.tree, hdr)
    if not os.path.exists(dst) or open(dst).read() != data:
        open(dst, "w").write(data)
        changed.append(hdr)

    if sync_makefile(a.tree, a.ref):
        changed.append("drivers/soc/apple/Makefile")

    rev = git(a.tree, "rev-parse", "--short", a.ref).strip()
    print(f"aurora {a.ref} @ {rev}: {len(changed)} file(s) updated")
    for c in changed:
        print("  ", c)


if __name__ == "__main__":
    main()
