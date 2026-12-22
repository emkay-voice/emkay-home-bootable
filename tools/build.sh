#!/usr/bin/env bash
# Build one of Emkay Home's images, with everything in it.
#
#   sudo tools/build.sh pc [VERSION]   -> out/emkay-home-VERSION-pc.img.xz
#   sudo tools/build.sh pi [VERSION]   -> out/emkay-home-VERSION-raspberry-pi.img.xz
#
#   pc  a PC or a VM, on Debian 13's own cloud image (nocloud). Run on an x86-64 machine
#   pi  a Raspberry Pi 4 or 5, on Raspberry Pi OS Lite (64-bit). Run on a 64-bit Arm machine
#
# The distribution's image, checked against its checksum, is laid out on a disk
# with two sides, and chroot/setup.sh runs inside it: Docker, the house's
# containers, Emkay itself. Nothing is fetched when the machine starts.
#
# A PC's disk (GPT; BIOS and UEFI, Secure Boot on):
#   bios       GRUB for a BIOS
#   esp        shim and GRUB, both Debian's signed ones; grub.cfg and which side starts
#   home-a     the system, side A
#   home-b     side B, for updates   } made at the first start, in the rest
#   home-data  what is yours         } of the disk (emkay-home-data)
# A Raspberry Pi's (MBR, as emkay-bootable's; the Pi's own A/B, autoboot.txt):
#   p1 boot-a, p2 boot-b, p3 side A   and at the first start p5 side B, p6 what is yours
#
# Beside the image, for updates: the system alone (….root.img.xz), a Pi's boot
# files (….boot.tar.xz), and what they are (….update.json).
set -euo pipefail
KIND="${1:?pc or pi}"
VERSION="${2:-dev}"
case "$KIND" in
	pc) NAME=pc; ARCH=x86_64 ;;
	pi) NAME=raspberry-pi; ARCH=aarch64 ;;
	*) echo "pc or pi" >&2; exit 1 ;;
esac
HERE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$HERE/work"; OUT="$HERE/out"; MNT="$WORK/mnt"
SIDE_MIB=12288
BOOT_MIB=512
DISKID=454d4b48      # a Pi's disk, by its MBR
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
[ "$(uname -m)" = "$ARCH" ] || { echo "run on a machine that is $ARCH" >&2; exit 1; }
# mounts of its own: a service of the build machine that starts meanwhile would
# otherwise hold on to the disk after it is unmounted here
[ -n "${OWN_MOUNTS:-}" ] || OWN_MOUNTS=1 exec unshare --mount --propagation private "$0" "$@"
REF_OVERRIDE="${EMKAY_HOME_REF:-}"
# shellcheck disable=SC1091
. "$HERE/pins.env"
REF="${REF_OVERRIDE:-$EMKAY_HOME_REF}"
sha="${GITHUB_SHA:-local}"; BUILD="$(date -u +%Y%m%d%H%M)-${sha:0:7}"
mkdir -p "$WORK" "$OUT" "$MNT"
cd "$WORK"
step() { echo; echo "##### $*"; }
LOOP=""; BASE=""
cleanup() {
	set +e
	[ -f "$MNT/run/dockerd.pid" ] && kill "$(cat "$MNT/run/dockerd.pid")" 2>/dev/null
	umount -R -l "$MNT" 2>/dev/null; umount -R -l "$WORK/base" "$WORK/bootfs" 2>/dev/null
	[ -n "$LOOP" ] && losetup -d "$LOOP"
	[ -n "$BASE" ] && losetup -d "$BASE"
}
trap cleanup EXIT

if [ "$KIND" = pc ]; then
	step "Debian 13"
	url=https://cloud.debian.org/images/cloud/trixie/latest
	file=debian-13-nocloud-amd64.qcow2
	curl -fsSL -o "$file" "$url/$file"
	curl -fsSL "$url/SHA512SUMS" | grep " $file\$" | sha512sum -c -
	qemu-img convert -O raw "$file" base.raw
else
	step "Raspberry Pi OS Lite (64-bit)"
	url=$(curl -fsSI https://downloads.raspberrypi.com/raspios_lite_arm64_latest | tr -d '\r' | sed -n 's/^location: //Ip' | tail -1)
	[ -n "$url" ] || { echo "no Raspberry Pi OS address" >&2; exit 1; }
	file=$(basename "$url")
	curl -fsSL -o "$file" "$url"
	curl -fsSL "$url.sha256" | sha256sum -c -
	xz -dc -T0 "$file" > base.raw
fi
rm -f "$file"

step "Emkay Home $REF"
rm -rf home.src; git init -q home.src
git -C home.src fetch -q --depth 1 "$EMKAY_HOME_REPO" "$REF"
git -C home.src checkout -q FETCH_HEAD
rm -rf bootable.src; git init -q bootable.src
git -C bootable.src fetch -q --depth 1 "$BOOTABLE_REPO" "$BOOTABLE_REF"
git -C bootable.src checkout -q FETCH_HEAD
SHA=$(git -C home.src rev-parse HEAD); TAG="sha-${SHA:0:7}"
echo "$SHA, its images: $TAG"

step "The disk"
base="emkay-home-$VERSION-$NAME"
name="$base.img"
rm -f "$name"
if [ "$KIND" = pc ]; then
	truncate -s "$((SIDE_MIB + BOOT_MIB + 8))M" "$name"
	sfdisk -q "$name" <<-EOF
	label: gpt
	start=1MiB, size=3MiB, type=21686148-6449-6E6F-744E-656564454649, name=bios
	size=${BOOT_MIB}MiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name=esp
	size=${SIDE_MIB}MiB, type=linux, name=home-a
	EOF
	BOOTP=2; BOOTDIR=boot/efi; BASEROOT=1; BASEBOOT=15; LABEL=HOMEESP
else
	truncate -s "$((4 + 2 * BOOT_MIB + SIDE_MIB))M" "$name"
	sfdisk -q "$name" <<-EOF
	label: dos
	label-id: 0x$DISKID
	start=4MiB, size=${BOOT_MIB}MiB, type=c
	size=${BOOT_MIB}MiB, type=c
	size=${SIDE_MIB}MiB, type=83
	EOF
	BOOTP=1; BOOTDIR=boot/firmware; BASEROOT=2; BASEBOOT=1; LABEL=HOMEBOOTA
fi
LOOP=$(losetup -fP --show "$name")
mkfs.vfat -F 32 -n "$LABEL" "${LOOP}p$BOOTP" >/dev/null
[ "$KIND" = pc ] || mkfs.vfat -F 32 -n HOMEBOOTB "${LOOP}p2" >/dev/null
mkfs.ext4 -q -L home-a -m 1 "${LOOP}p3"
mount "${LOOP}p3" "$MNT"
BASE=$(losetup -rfP --show base.raw); mkdir -p base
mount -o ro "${BASE}p$BASEROOT" base
cp -a base/. "$MNT/"
umount base
mkdir -p "$MNT/$BOOTDIR"; mount "${LOOP}p$BOOTP" "$MNT/$BOOTDIR"
mount -o ro "${BASE}p$BASEBOOT" base; cp -r base/. "$MNT/$BOOTDIR/"; umount base
losetup -d "$BASE"; BASE=""; rm -f base.raw

step "Emkay and Emkay Blocks, as the house serves them"
# (Docker doesn't see what is mounted here: in a folder of its own, then moved)
site="$WORK/site"; rm -rf "$site"; mkdir -p "$site"; chown 1000:1000 "$site"
docker run --rm -v "$site:/emkay-site" --entrypoint python "ghcr.io/emkay-voice/emkay-home:$TAG" -c '
import logging; logging.basicConfig(level=logging.INFO)
from emkay_home import site
site.EMKAY._update_blocking(); site.BLOCKS._update_blocking()'
du -sh "$site"
mkdir -p "$MNT/usr/share/emkay-home"; cp -a "$site" "$MNT/usr/share/emkay-home/site"; rm -rf "$site"

step "Into the image"
cp -a --no-preserve=ownership "$HERE/rootfs/." "$MNT/"
# how an update is fetched, checked and written: emkay-bootable's own, as it is
install -D -m 644 bootable.src/rootfs/usr/local/sbin/emkay-update "$MNT/usr/local/lib/emkay-home/emkay_update.py"
mkdir -p "$MNT/tmp/build"; cp -a --no-preserve=ownership home.src "$MNT/tmp/build/home"
cp "$HERE/chroot/setup.sh" "$MNT/tmp/build/"
cp -a "$MNT/etc/resolv.conf" resolv.image 2>/dev/null || true
rm -f "$MNT/etc/resolv.conf"; cat /etc/resolv.conf > "$MNT/etc/resolv.conf"
mount -t proc proc "$MNT/proc"
mount --rbind /sys "$MNT/sys"; mount --make-rslave "$MNT/sys"
mount --rbind /dev "$MNT/dev"; mount --make-rslave "$MNT/dev"
mount -t tmpfs tmpfs "$MNT/run"
printf '#!/bin/sh\nexit 101\n' > "$MNT/usr/sbin/policy-rc.d"; chmod 755 "$MNT/usr/sbin/policy-rc.d"
chroot "$MNT" env VERSION="$VERSION" BUILD="$BUILD" KIND="$KIND" SIDE_MIB="$SIDE_MIB" DISKID="$DISKID" HOME_SHA="$SHA" TAG="$TAG" \
	OVOS_VERSION="$OVOS_VERSION" /bin/bash /tmp/build/setup.sh
if [ "$KIND" = pc ]; then
	grub-install --target=i386-pc --directory="$MNT/usr/lib/grub/i386-pc" \
		--boot-directory="$MNT/boot/efi/emkay-home/bios" --modules="part_gpt fat" "$LOOP"
	printf 'configfile /emkay-home/grub.cfg\n' > "$MNT/boot/efi/emkay-home/bios/grub/grub.cfg"
fi
rm -rf "$MNT/tmp/build" "$MNT/usr/sbin/policy-rc.d" "$MNT/etc/resolv.conf"
[ -L resolv.image ] || [ -e resolv.image ] && cp -a resolv.image "$MNT/etc/resolv.conf"

step "Nothing of a first start in it"
bad=0
case "$(cat "$MNT/etc/machine-id" 2>/dev/null || true)" in ""|uninitialized) ;; *) echo "machine-id is set"; bad=1 ;; esac
ls "$MNT"/etc/ssh/ssh_host_*_key 2>/dev/null && bad=1
[ -z "$(ls -A "$MNT/var/lib/docker/volumes" 2>/dev/null | grep -v -e metadata.db -e backingFsBlockDev)" ] || { echo "there are volumes"; bad=1; }
[ "$bad" = 0 ] || exit 1
used=$(df --output=used -m "$MNT" | tail -1)
echo "the system takes $used MB of a side's $SIDE_MIB MB"
[ $((used * 100 / SIDE_MIB)) -lt 85 ] || { echo "too big for a side: raise SIDE_MIB" >&2; exit 1; }
if [ "$KIND" = pi ]; then
	tar -C "$MNT/$BOOTDIR" --owner=0 --group=0 -cJf "$OUT/$base.boot.tar.xz" .
	# side A starts; a trial start ("reboot '0 tryboot'") goes to side B
	printf '[all]\ntryboot_a_b=1\nboot_partition=1\n[tryboot]\nboot_partition=2\n' > "$MNT/$BOOTDIR/autoboot.txt"
fi
umount -R "$MNT"
e2fsck -fy "${LOOP}p3" || [ $? = 1 ]
zerofree "${LOOP}p3"
# the system alone: what an update writes to the other side
root="$base.root.img"
dd if="${LOOP}p3" of="$root" bs=4M conv=sparse status=none
losetup -d "$LOOP"; LOOP=""
resize2fs -M "$root" >/dev/null
blocks=$(dumpe2fs -h "$root" 2>/dev/null | awk -F: '/^Block count/ { print $2 + 0 }')
truncate -s $((blocks * 4096)) "$root"

step "Pack it"
# (a quick one is bigger, and enough to try)
for f in "$name" "$root"; do xz -T0 "-${XZ_LEVEL:-6}" -f "$f"; mv "$f.xz" "$OUT/"; done
cd "$OUT"
python3 - "$base" "$VERSION" "$BUILD" "$NAME" "$((blocks * 4096))" "$SHA" <<'PY'
import hashlib, json, os, sys
base, version, build, kind, size, home = sys.argv[1:]
def part(f):
    h = hashlib.sha256()
    with open(f, "rb") as fh:
        while b := fh.read(1 << 20):
            h.update(b)
    return {"file": f, "sha256": h.hexdigest()}
root = {**part(f"{base}.root.img.xz"), "bytes": int(size)}
boot = f"{base}.boot.tar.xz"
json.dump({"version": version, "build": build, "kind": kind, "home": home, "root": root,
           # a PC has no boot files of its own: its kernel is in the root
           "boot": part(boot) if os.path.exists(boot) else root}, open(f"{base}.update.json", "w"), indent=2)
PY
cat "$base.update.json"
sha256sum "$base".*xz "$base.update.json" > "$base.sha256"
ls -l "$OUT"
