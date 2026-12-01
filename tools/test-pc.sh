#!/usr/bin/env bash
# Boot the PC image in QEMU and watch its first boot from outside, as a
# browser on the network would: the "getting ready" page must answer on
# port 80 and get to fetching Emkay Home. With --full it waits until the
# house itself answers (Emkay Home's /api/info), which pulls a few GB.
# With --usb the image is a USB stick next to an empty disk inside the "PC":
# the first boot must ask where the house should live, copy itself to the
# disk, and – when the stick is pulled out – start again from the disk.
#
#   tools/test-pc.sh out/emkay-home-dev-pc.img.xz [--full | --usb]
set -euo pipefail
IMG="${1:?the .img.xz}"; FULL="${2:-}"
WORK="$(mktemp -d)"
# a port nobody has – not even the QEMU of a test just before, still going away
PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
trap 'kill "$QEMU" 2>/dev/null && wait "$QEMU" 2>/dev/null; rm -rf "$WORK"' EXIT
xz -dc "$IMG" > "$WORK/disk.raw"
if [ "$FULL" = --usb ]; then
  truncate -s 24G "$WORK/inside.raw"            # the PC's own disk, empty
  DISKS=(-drive "file=$WORK/inside.raw,format=raw,if=virtio"
         -drive "if=none,id=stick,file=$WORK/disk.raw,format=raw"
         -device qemu-xhci -device "usb-storage,drive=stick,id=stickdev,removable=on")
else
  truncate -s 24G "$WORK/disk.raw"               # a bigger "stick": the first boot grows into it
  DISKS=(-drive "file=$WORK/disk.raw,format=raw,if=virtio")
fi
OVMF=$(ls /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd /usr/share/edk2/ovmf/OVMF_CODE.fd 2>/dev/null | head -1 || true)
KVM=""; [ -w /dev/kvm ] && KVM="-enable-kvm -cpu host"
# shellcheck disable=SC2086
qemu-system-x86_64 $KVM -m 4096 -smp 4 ${OVMF:+-bios "$OVMF"} \
  "${DISKS[@]}" -monitor "unix:$WORK/monitor,server,nowait" \
  -nic "user,model=virtio-net-pci,hostfwd=tcp::$PORT-:80" \
  -display none -serial "file:$WORK/serial.log" &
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
  echo; echo "--- serial"; grep -av "audit:" "$WORK/serial.log" | tail -80 | sed 's/\x1b\[[0-9;]*m//g'; return 1
}
status() { curl -fsS -m 5 "http://127.0.0.1:$PORT/status" 2>/dev/null; }
# the whole page first: grep -q stops reading at the first match, and with pipefail the cut-off curl fails
page_up() { local page; page=$(curl -fsS -m 10 "http://127.0.0.1:$PORT/" 2>/dev/null) && [[ $page == *"Emkay Home"* ]]; }
fetching() { status | grep -q '"step": "house"' || house_up; }   # or done already: a fast runner is a house in seconds
house_up() { curl -fsS -m 5 "http://127.0.0.1:$PORT/api/info" 2>/dev/null | python3 -c 'import json, sys; json.load(sys.stdin)'; }
failed() { status | grep -q '"failed": true'; }

wait_for 900 "the getting-ready page answers" page_up
if [ "$FULL" = --usb ]; then
  asking() { status | grep -q '"step": "choose"'; }
  copied() { status | grep -q '"step": "copied"'; }
  wait_for 600 "it asks where the house should live" asking
  status
  curl -fsS -m 5 -X POST -H 'Content-Type: application/json' -d '{"disk": "vda"}' "http://127.0.0.1:$PORT/choose"
  wait_for 900 "it has copied itself to the PC's own disk" copied
  # pull out the stick
  python3 -c 'import socket, sys, time; s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(1); s.recv(4096); s.sendall(b"device_del stickdev\n"); time.sleep(1)' "$WORK/monitor"
  sleep 20
  wait_for 900 "the getting-ready page answers again, from the PC's own disk" page_up
fi
wait_for 600 "the first boot is fetching Emkay Home" fetching
if [ "$FULL" = --full ]; then
  wait_for 3600 "the house answers" house_up
  echo "the house says: $(curl -fsS -m 5 "http://127.0.0.1:$PORT/api/info")"
fi
! failed || { echo "✗ the first boot says it failed"; status; exit 1; }
