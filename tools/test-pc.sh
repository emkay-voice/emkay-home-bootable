#!/usr/bin/env bash
# Start the PC image in QEMU and watch it from outside, as a browser on the
# network would – with no internet: the "getting ready" page must answer, then
# the house itself with Emkay in it, and OpenVoiceOS must come up with its skills.
#
#   tools/test-pc.sh IMAGE.img.xz [--secure | --bios | --usb]
#
#   --secure  UEFI with Secure Boot on (the default)
#   --bios    an old PC's BIOS
#   --usb     the image is a USB stick next to an empty disk inside the "PC": it
#             must ask where the house should live, copy itself to the disk, and –
#             when the stick is pulled out – start from the disk
set -euo pipefail
IMG="${1:?the .img.xz}"; HOW="${2:---secure}"
WORK="$(mktemp -d "${TMPDIR:-/var/tmp}/test-pc.XXXXXX")"
PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
trap 'kill "$QEMU" 2>/dev/null && wait "$QEMU" 2>/dev/null; rm -rf "$WORK"' EXIT
xz -dc -T0 "$IMG" | dd of="$WORK/disk.raw" bs=4M iflag=fullblock conv=sparse status=none
if [ "$HOW" = --usb ]; then
  truncate -s 32G "$WORK/inside.raw"            # the PC's own disk, empty
  DISKS=(-drive "file=$WORK/inside.raw,format=raw,if=virtio,cache=unsafe,discard=unmap"
         -drive "if=none,id=stick,file=$WORK/disk.raw,format=raw,cache=unsafe"
         -device qemu-xhci -device "usb-storage,drive=stick,id=stickdev,removable=on")
else
  truncate -s 32G "$WORK/disk.raw"
  DISKS=(-drive "file=$WORK/disk.raw,format=raw,if=virtio,cache=unsafe")
fi
MACHINE=(-machine q35)
if [ "$HOW" != --bios ]; then
  cp /usr/share/OVMF/OVMF_VARS_4M.ms.fd "$WORK/vars.fd"       # Microsoft's keys, as in a PC from a shop
  MACHINE=(-machine q35,smm=on -global driver=cfi.pflash01,property=secure,value=on
           -drive if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd
           -drive "if=pflash,format=raw,unit=1,file=$WORK/vars.fd")
fi
[ -w /dev/kvm ] && MACHINE+=(-enable-kvm -cpu host)
# what the machine writes in its log, on a second serial line (a login prompt has
# the first): a unit only this test
# gives it (a systemd credential), so nothing of it is in the image
b64() { printf "$1" | base64 -w0; }
MACHINE+=(-smbios "type=11,value=io.systemd.credential.binary:systemd.extra-unit.test-log.service=$(b64 '[Service]\nExecStart=/usr/bin/journalctl -b -f -n all -o short-monotonic --no-hostname -u emkay-home-page -u emkay-home-where -u emkay-home-data -u emkay-home -u docker\nStandardOutput=file:/dev/ttyS1\n')"
          -smbios "type=11,value=io.systemd.credential.binary:systemd.unit-dropin.multi-user.target=$(b64 '[Unit]\nWants=test-log.service\n')")
qemu-system-x86_64 "${MACHINE[@]}" -m 4096 -smp 4 "${DISKS[@]}" -monitor "unix:$WORK/monitor,server,nowait" \
  -nic "user,model=virtio-net-pci,restrict=on,hostfwd=tcp::$PORT-:80" \
  -display none -serial "file:$WORK/serial.log" -serial "file:$WORK/journal.log" &
QEMU=$!

wait_for() {   # wait_for SECONDS WHAT TEST…
  local until=$((SECONDS + $1)) what="$2"; shift 2
  while [ $SECONDS -lt $until ]; do
    if "$@"; then echo "✓ $what (after ${SECONDS}s)"; return 0; fi
    kill -0 "$QEMU" 2>/dev/null || { echo "✗ QEMU stopped"; break; }
    sleep 5
  done
  echo "✗ $what"; echo "--- the page"; curl -sS -m 10 -o /dev/null -w '%{http_code}, %{size_download} bytes, %{time_total}s\n' "http://127.0.0.1:$PORT/" || true
  echo "--- what the page says"; curl -sS -m 5 "http://127.0.0.1:$PORT/status" || true
  echo; echo "--- the house's log"; grep -av "dockerd" "$WORK/journal.log" | tail -80; echo "--- serial"; grep -av "audit:" "$WORK/serial.log" | tail -150 | sed 's/\x1b\[[0-9;]*m//g'; return 1
}
status() { curl -fsS -m 5 "http://127.0.0.1:$PORT/status" 2>/dev/null; }
step_is() { status | grep -q "\"step\": \"$1\""; }
house_up() { curl -fsS -m 5 "http://127.0.0.1:$PORT/api/info" 2>/dev/null | python3 -c 'import json, sys; json.load(sys.stdin)' 2>/dev/null; }
page_or_house() { step_is starting || house_up; }
says() { grep -aq "$1" "$WORK/serial.log" "$WORK/journal.log"; }

if [ "$HOW" = --usb ]; then
  wait_for 300 "it asks where the house should live" step_is choose
  status
  curl -fsS -m 5 -X POST -H 'Content-Type: application/json' -d '{"disk": "vda"}' "http://127.0.0.1:$PORT/choose"
  wait_for 900 "it has copied itself to the PC's own disk" step_is copied
  python3 -c 'import socket, sys, time; s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(1); s.recv(4096); s.sendall(b"device_del stickdev\n"); time.sleep(1)' "$WORK/monitor"
  sleep 10
fi
wait_for 300 "the getting-ready page answers" page_or_house
wait_for 600 "the house answers, without internet" house_up
wait_for 900 "OpenVoiceOS is ready" says "OpenVoiceOS is ready"
[ "$HOW" = --bios ] || { says "Secure boot enabled" && echo "✓ Secure Boot is on"; }
code=$(curl -s -m 10 -o /dev/null -w '%{http_code}' -L --max-redirs 0 "http://127.0.0.1:$PORT/emkay/" || true)
echo "Emkay on the house: HTTP $code"
grep -aE "emkay-home[a-z-]*(\[[0-9]+\])?: " "$WORK/journal.log" | grep -aE "MB left|free for|putting|answers|ready" 
