#!/usr/bin/env python3
"""Put Emkay Home's first boot into a disk image – without root.

    tools/customize.py IMAGE --kind pi|pc [--ref main]

IMAGE is a raw disk image: Raspberry Pi OS Lite (the root file system is
partition 2) or Debian's nocloud image for PCs (partition 1). Its root
partition is copied out, changed with debugfs (e2fsprogs) – the files in
image/files/, the two services switched on, the name emkay-home – and copied
back. No loop devices, no mounting, no sudo: it runs the same in GitHub
Actions and on anyone's laptop.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
FILES = HERE / "image" / "files"
SERVICES = ["emkay-home-firstboot.service", "emkay-home-setup-page.service"]
HOSTNAME = "emkay-home"
ROOT_PARTITION = {"pi": 2, "pc": 1}
CHUNK = 16 << 20


def partition(image: Path, number: int):
    """(offset, size) in bytes of a partition, from sfdisk's table."""
    table = json.loads(subprocess.check_output(["sfdisk", "-J", str(image)]))["partitiontable"]
    sector = table.get("sectorsize", 512)
    for p in table["partitions"]:
        if p["node"].endswith(str(number)) and not p["node"][-len(str(number)) - 1].isdigit():
            return p["start"] * sector, p["size"] * sector
    sys.exit(f"{image}: no partition {number}")


def copy(src, dst, src_at, dst_at, size):
    src.seek(src_at)
    dst.seek(dst_at)
    while size:
        b = src.read(min(size, CHUNK))
        if not b:
            sys.exit("the image ended early")
        dst.write(b)
        size -= len(b)


def debugfs(fs: Path, commands: list[str]) -> str:
    """Run debugfs commands on a file system; its output (errors included)."""
    with tempfile.NamedTemporaryFile("w", suffix=".cmds", delete=False) as f:
        f.write("\n".join(commands) + "\n")
    try:
        r = subprocess.run(["debugfs", "-w", "-f", f.name, str(fs)], capture_output=True, text=True)
        return r.stdout + r.stderr
    finally:
        os.unlink(f.name)


def read(fs: Path, path: str) -> str:
    r = subprocess.run(["debugfs", "-R", f"cat {path}", str(fs)], capture_output=True, text=True)
    return r.stdout


def put(tmp: Path, path: str, text: str, mode: int = 0o644):
    """A file with this text at path (replacing it), owned by root."""
    local = tmp / path.strip("/").replace("/", "_")
    local.write_text(text)
    return [f"rm {path}", f"write {local} {path}", f"sif {path} mode 0{0o100000 | mode:o}",
            f"sif {path} uid 0", f"sif {path} gid 0"]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("image", type=Path)
    ap.add_argument("--kind", choices=sorted(ROOT_PARTITION), required=True)
    ap.add_argument("--ref", default="main", help="the emkay-home branch or tag the first boot installs")
    a = ap.parse_args()

    at, size = partition(a.image, ROOT_PARTITION[a.kind])
    with tempfile.TemporaryDirectory() as t:
        tmp = Path(t)
        fs = tmp / "root.ext4"
        with open(a.image, "rb") as src, open(fs, "wb") as dst:
            copy(src, dst, at, 0, size)

        cmds = []
        # image/files/: directories first, then the files with their modes
        for d in sorted(p for p in FILES.rglob("*") if p.is_dir()):
            cmds.append(f"mkdir /{d.relative_to(FILES)}")
        for f in sorted(p for p in FILES.rglob("*") if p.is_file()):
            path = f"/{f.relative_to(FILES)}"
            mode = 0o755 if os.access(f, os.X_OK) else 0o644
            cmds += [f"rm {path}", f"write {f} {path}", f"sif {path} mode 0{0o100000 | mode:o}",
                     f"sif {path} uid 0", f"sif {path} gid 0"]
        # what the first boot needs to know
        cmds.append("mkdir /etc/emkay-home")
        cmds += put(tmp, "/etc/emkay-home/image.conf",
                    f"# Written when this image was built (emkay-home-bootable).\nIMAGE={a.kind}\nEMKAY_HOME_REF={a.ref}\n")
        # the services, switched on as systemctl enable would
        cmds.append("mkdir /etc/systemd/system/multi-user.target.wants")
        for s in SERVICES:
            link = f"/etc/systemd/system/multi-user.target.wants/{s}"
            cmds += [f"rm {link}", f"symlink {link} /etc/systemd/system/{s}"]
        # Debian's own first-boot questions (locale, keyboard, root password)
        # would wait on a screen nobody looks at: the house is set up from its page
        if a.kind == "pc":
            cmds += ["rm /etc/systemd/system/systemd-firstboot.service",
                     "symlink /etc/systemd/system/systemd-firstboot.service /dev/null"]
        # the house's name on the network: emkay-home.local
        old = read(fs, "/etc/hostname").strip()
        cmds += put(tmp, "/etc/hostname", HOSTNAME + "\n")
        hosts = read(fs, "/etc/hosts")
        lines = [ln for ln in hosts.splitlines() if not ln.startswith("127.0.1.1")]
        cmds += put(tmp, "/etc/hosts", "\n".join(lines + [f"127.0.1.1\t{HOSTNAME}"]) + "\n")

        out = debugfs(fs, cmds)
        # "rm" of something that isn't there, and "mkdir" of what is, are fine
        problems = [ln for ln in out.splitlines()
                    if ("rror" in ln or "not found" in ln.lower() or "already exists" in ln.lower() or "Couldn't" in ln)
                    and not ln.startswith(("rm:", "mkdir:")) and "File not found by ext2_lookup" not in ln
                    and "Ext2 directory already exists" not in ln]
        if problems:
            sys.exit("debugfs:\n" + "\n".join(problems))
        check = subprocess.run(["e2fsck", "-fn", str(fs)], capture_output=True, text=True)
        if check.returncode not in (0, 1):
            sys.exit("e2fsck:\n" + check.stdout + check.stderr)

        with open(fs, "rb") as src, open(a.image, "r+b") as dst:
            copy(src, dst, 0, at, size)
    print(f"{a.image}: Emkay Home's first boot is in ({a.kind}, emkay-home {a.ref}); was called {old or '-'}, now {HOSTNAME}")


if __name__ == "__main__":
    main()
