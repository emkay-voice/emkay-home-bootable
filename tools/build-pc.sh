#!/usr/bin/env bash
# Build Emkay Home's image for a PC or a VM, with everything in it.
#
#   sudo tools/build-pc.sh [VERSION]   -> out/emkay-home-VERSION-pc.img.xz
#
# Debian 13's own cloud image (nocloud), checked against its checksum, is laid
# out on a disk with two sides, and chroot/setup.sh runs inside it: Docker, the
# house's containers, Emkay itself. Nothing is fetched when the machine starts.
#
# The disk (GPT; BIOS and UEFI, Secure Boot on):
#   bios     GRUB for a BIOS
#   esp      shim and GRUB, both Debian's signed ones; grub.cfg and which side starts
#   home-a   the system, side A
#   home-b   side B, for updates        } made at the first start, in the rest
#   home-data  what is yours            } of the disk (emkay-home-data)
set -euo pipefail
VERSION="${1:-dev}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$HERE/work"; OUT="$HERE/out"; MNT="$WORK/mnt"
SIDE_MIB=12288
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "run on an x86-64 machine" >&2; exit 1; }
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
	umount -R -l "$MNT" 2>/dev/null; umount -l "$WORK/base" 2>/dev/null
	[ -n "$LOOP" ] && losetup -d "$LOOP"
	[ -n "$BASE" ] && losetup -d "$BASE"
}
trap cleanup EXIT

step "Debian 13"
url=https://cloud.debian.org/images/cloud/trixie/latest
file=debian-13-nocloud-amd64.qcow2
curl -fsSL -o "$file" "$url/$file"
curl -fsSL "$url/SHA512SUMS" | grep " $file\$" | sha512sum -c -
qemu-img convert -O raw "$file" base.raw

step "Emkay Home $REF"
rm -rf home.src; git init -q home.src
git -C home.src fetch -q --depth 1 "$EMKAY_HOME_REPO" "$REF"
git -C home.src checkout -q FETCH_HEAD
SHA=$(git -C home.src rev-parse HEAD); TAG="sha-${SHA:0:7}"
echo "$SHA, its images: $TAG"

step "The disk"
name="emkay-home-$VERSION-pc.img"
rm -f "$name"
truncate -s "$((SIDE_MIB + 520))M" "$name"
sfdisk -q "$name" <<EOF
label: gpt
start=1MiB, size=3MiB, type=21686148-6449-6E6F-744E-656564454649, name=bios
size=512MiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name=esp
size=${SIDE_MIB}MiB, type=linux, name=home-a
EOF
LOOP=$(losetup -fP --show "$name")
mkfs.vfat -F 32 -n HOMEESP "${LOOP}p2" >/dev/null
mkfs.ext4 -q -L home-a -m 1 "${LOOP}p3"
mount "${LOOP}p3" "$MNT"
BASE=$(losetup -rfP --show base.raw); mkdir -p base
mount -o ro "${BASE}p1" base
cp -a base/. "$MNT/"
umount base
mkdir -p "$MNT/boot/efi"; mount "${LOOP}p2" "$MNT/boot/efi"
mount -o ro "${BASE}p15" base; cp -r base/. "$MNT/boot/efi/"; umount base
losetup -d "$BASE"; BASE=""; rm -f base.raw
(cd "$MNT/boot/efi" && find . -type f)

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
rm -rf "$MNT/usr/local/share/emkay-home-setup"
cp -a --no-preserve=ownership "$HERE/image/files/usr/local/share/emkay-home-setup" "$MNT/usr/local/share/"
mkdir -p "$MNT/tmp/build"; cp -a --no-preserve=ownership home.src "$MNT/tmp/build/home"
cp "$HERE/chroot/setup.sh" "$MNT/tmp/build/"
cp -a "$MNT/etc/resolv.conf" resolv.image 2>/dev/null || true
rm -f "$MNT/etc/resolv.conf"; cat /etc/resolv.conf > "$MNT/etc/resolv.conf"
mount -t proc proc "$MNT/proc"
mount --rbind /sys "$MNT/sys"; mount --make-rslave "$MNT/sys"
mount --rbind /dev "$MNT/dev"; mount --make-rslave "$MNT/dev"
mount -t tmpfs tmpfs "$MNT/run"
printf '#!/bin/sh\nexit 101\n' > "$MNT/usr/sbin/policy-rc.d"; chmod 755 "$MNT/usr/sbin/policy-rc.d"
chroot "$MNT" env VERSION="$VERSION" BUILD="$BUILD" KIND=pc SIDE_MIB="$SIDE_MIB" HOME_SHA="$SHA" TAG="$TAG" \
	OVOS_VERSION="$OVOS_VERSION" /bin/bash /tmp/build/setup.sh
grub-install --target=i386-pc --directory="$MNT/usr/lib/grub/i386-pc" \
	--boot-directory="$MNT/boot/efi/emkay-home/bios" --modules="part_gpt fat" "$LOOP"
printf 'configfile /emkay-home/grub.cfg\n' > "$MNT/boot/efi/emkay-home/bios/grub/grub.cfg"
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
umount -R "$MNT"
e2fsck -fy "${LOOP}p3" || [ $? = 1 ]
zerofree "${LOOP}p3"
losetup -d "$LOOP"; LOOP=""

step "Pack it"
# (a quick one is bigger, and enough to try)
xz -T0 "-${XZ_LEVEL:-6}" -f "$name"
mv "$name.xz" "$OUT/"
(cd "$OUT" && sha256sum "$name.xz" > "$name.xz.sha256")
ls -l "$OUT"
