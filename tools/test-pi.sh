#!/usr/bin/env bash
# Try the Raspberry Pi image on a 64-bit Arm machine: its disk is divided as at a
# first start, and its system is started in a container (systemd-nspawn) without
# any network – a Pi itself can't be had in CI. The house must come up from what is
# in the image, and OpenVoiceOS with its skills.
#
#   sudo tools/test-pi.sh IMAGE.img.xz
set -euo pipefail
IMG="${1:?the .img.xz}"
WORK="$(mktemp -d /var/tmp/test-pi.XXXXXX)"; ROOT="$WORK/root"; NAME=emkay-home-test
cleanup() {
	set +e
	machinectl terminate $NAME 2>/dev/null; sleep 2
	umount -R -l "$ROOT" 2>/dev/null; losetup -d "$LOOP" 2>/dev/null; rm -rf "$WORK"
}
trap cleanup EXIT
xz -dc -T0 "$IMG" | dd of="$WORK/disk.img" bs=4M iflag=fullblock conv=sparse status=none
truncate -s 32G "$WORK/disk.img"
LOOP=$(losetup -fP --show "$WORK/disk.img")
mkdir -p "$ROOT"; mount "${LOOP}p1" "$ROOT"
echo "--- autoboot.txt"; cat "$ROOT/autoboot.txt"; echo "--- cmdline.txt"; cat "$ROOT/cmdline.txt"
umount "$ROOT"; mount "${LOOP}p3" "$ROOT"

echo "--- the disk, divided"
mount --bind /dev "$ROOT/dev"; mount -t proc proc "$ROOT/proc"; mount --bind /sys "$ROOT/sys"
chroot "$ROOT" /usr/local/sbin/emkay-home-data divide "$LOOP"
umount "$ROOT/dev" "$ROOT/proc" "$ROOT/sys"
sfdisk -l "$LOOP"
[ -b "${LOOP}p5" ] && [ "$(blkid -s LABEL -o value "${LOOP}p6")" = home-data ] && echo "✓ side B and the data partition are there"

echo "--- the house, in a container"
mkdir -p "$WORK/data"; mount "${LOOP}p6" "$WORK/data"
mask=()
for u in boot-firmware.mount rpi-resize.service rpi-resize-swap-file.service cloud-init-local.service cloud-init-main.service \
	cloud-init-network.service cloud-config.service cloud-final.service cloud-init.service systemd-remount-fs.service \
	NetworkManager-wait-online.service systemd-networkd-wait-online.service; do mask+=("systemd.mask=$u"); done
SYSTEMD_SECCOMP=0 systemd-nspawn -q -D "$ROOT" --machine=$NAME --boot --register=yes --private-network \
	--capability=all --system-call-filter="add_key keyctl bpf perf_event_open" --bind="$WORK/data:/data" \
	-- "${mask[@]}" > "$WORK/console.log" 2>&1 &
in_it() { systemd-run -q -M $NAME --wait --pipe -- "$@"; }
fail() {
	echo "✗ $1"; tail -20 "$WORK/console.log"
	in_it journalctl -b --no-pager -o short-monotonic -u 'emkay-home*' -u docker | grep -v dockerd | tail -120 || true
	in_it docker ps -a || true
	in_it systemctl --failed --no-pager || true
	exit 1
}
start=$SECONDS
until in_it curl -fsS -m 5 http://127.0.0.1/api/info > /dev/null 2>&1; do
	[ $((SECONDS - start)) -lt 600 ] || fail "the house did not answer"
	sleep 5
done
echo "✓ the house answers, without a network (after $((SECONDS - start))s)"
until [ "$(in_it systemctl is-active emkay-home.service 2>/dev/null | tr -d '\r')" = active ]; do
	[ $((SECONDS - start)) -lt 1500 ] || fail "OpenVoiceOS did not get ready"
	sleep 5
done
echo "✓ OpenVoiceOS is ready (after $((SECONDS - start))s)"
[ "$(in_it systemctl is-enabled ssh.service 2>/dev/null | tr -d '\r')" = disabled ] && echo "✓ SSH is off" || fail "SSH is on"
in_it emkay-home-update status || fail "emkay-home-update"
in_it journalctl -b --no-pager -o short-monotonic -u emkay-home -u emkay-home-data -u emkay-home-wifi | grep -E 'emkay-home[a-z-]*: ' | tail
umount "$WORK/data" 2>/dev/null || true
