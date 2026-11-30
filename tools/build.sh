#!/usr/bin/env bash
# Build one of the ready-made Emkay Home images – no root needed.
#
#   tools/build.sh pi|pc [VERSION] [EMKAY_HOME_REF]
#
#   pi  Raspberry Pi OS Lite (64-bit), for a Raspberry Pi 4 or 5
#       -> out/emkay-home-VERSION-raspberry-pi.img.xz
#   pc  Debian 13 (trixie, the nocloud image), for a PC or a VM, BIOS and UEFI
#       -> out/emkay-home-VERSION-pc.img.xz
#
# Both are the distribution's own image, checked against its published
# checksum, with Emkay Home's first boot put in by tools/customize.py. The
# first boot installs Emkay Home from EMKAY_HOME_REF (default: main) with
# the same installer as the one line on emkay.ai.
set -euo pipefail
KIND="${1:?pi or pc}"
VERSION="${2:-dev}"
REF="${3:-main}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$HERE/work"; OUT="$HERE/out"
mkdir -p "$WORK" "$OUT"
cd "$WORK"

case "$KIND" in
  pi)
    # the newest Raspberry Pi OS Lite, 64-bit; its .sha256 sits next to it
    url=$(curl -fsSI https://downloads.raspberrypi.com/raspios_lite_arm64_latest | tr -d '\r' | sed -n 's/^location: //Ip' | tail -1)
    [ -n "$url" ] || { echo "no Raspberry Pi OS address" >&2; exit 1; }
    file=$(basename "$url")
    [ -f "$file" ] || curl -fsSL -o "$file" "$url"
    curl -fsSL "$url.sha256" | sha256sum -c -
    echo "Raspberry Pi OS: $file"
    xz -dkf -T0 "$file"
    img="${file%.xz}"
    name="emkay-home-$VERSION-raspberry-pi.img"
    ;;
  pc)
    base=https://cloud.debian.org/images/cloud/trixie/latest
    file=debian-13-nocloud-amd64.qcow2
    curl -fsSL -o "$file" "$base/$file"
    curl -fsSL "$base/SHA512SUMS" | grep " $file\$" | sha512sum -c -
    echo "Debian: $base/$file"
    img=debian-13-nocloud-amd64.raw
    qemu-img convert -O raw "$file" "$img"
    name="emkay-home-$VERSION-pc.img"
    ;;
  *) echo "pi or pc" >&2; exit 1 ;;
esac

mv "$img" "$name"
python3 "$HERE/tools/customize.py" "$name" --kind "$KIND" --ref "$REF"
xz -T0 -6 -f "$name"
mv "$name.xz" "$OUT/"
(cd "$OUT" && sha256sum "$name.xz" > "$name.xz.sha256")
ls -l "$OUT/$name.xz"
