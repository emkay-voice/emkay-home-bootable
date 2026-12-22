#!/usr/bin/env bash
# Start the PC image in QEMU and watch it from outside, as a browser on the
# network would – with no internet: the "getting ready" page must answer, then
# the house itself with Emkay in it, and OpenVoiceOS must come up with its skills.
#
#   tools/test-pc.sh IMAGE.img.xz [--secure | --bios | --usb | --update]
#
#   --secure  UEFI with Secure Boot on (the default)
#   --bios    an old PC's BIOS
#   --usb     the image is a USB stick next to an empty disk inside the "PC": it
#             must ask where the house should live, copy itself to the disk, and –
#             when the stick is pulled out – start from the disk
#   --update  a good update must become the one that starts, with what is yours
#             kept; one that can't start, and one where the house doesn't come
#             up, must leave the old one running. Needs the .root.img.xz and
#             .update.json next to the image, and sudo (to break them)
set -euo pipefail
IMG="${1:?the .img.xz}"; HOW="${2:---secure}"
WORK="$(mktemp -d "${TMPDIR:-/var/tmp}/test-pc.XXXXXX")"
port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
PORT=$(port); TLS=$(port); SSH=$(port)
SERVER=
trap 'set +e; [ -z "$SERVER" ] || kill $SERVER 2>/dev/null; kill "$QEMU" 2>/dev/null && wait "$QEMU" 2>/dev/null; rm -rf "$WORK"' EXIT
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
# the first): a unit only this test gives it (a systemd credential), so nothing of
# it is in the image. For --update another one, that does the updates it is told to
b64() { printf "$1" | base64 -w0; }
MACHINE+=(-smbios "type=11,value=io.systemd.credential.binary:systemd.extra-unit.test-log.service=$(b64 '[Service]\nExecStart=/usr/bin/journalctl -b -f -n all -o short-monotonic --no-hostname -u emkay-home-page -u emkay-home-where -u emkay-home-data -u emkay-home -u emkay-home-confirm -u docker\nStandardOutput=file:/dev/ttyS1\n')"
          -smbios "type=11,value=io.systemd.credential.binary:systemd.unit-dropin.multi-user.target=$(b64 '[Unit]\nWants=test-log.service test-update.service\n')")
NET=restrict=on
if [ "$HOW" = --update ]; then
  NET=restrict=off
  UPDATES="$WORK/updates"; WEB=$(port); DIR="$(dirname "$IMG")"
  tell_it() { echo "$1" > "$UPDATES/go"; }
  offer() {    # offer NAME ROOT.img.xz: an update of that name, with this system in it
    mkdir -p "$UPDATES/$1"; ln -f "$2" "$UPDATES/$1/root.img.xz" 2>/dev/null || cp "$2" "$UPDATES/$1/root.img.xz"
    python3 - "$DIR"/*-pc.update.json "$UPDATES/$1" "$1" <<'PY'
import hashlib, json, sys
m, d, name = json.load(open(sys.argv[1])), sys.argv[2], sys.argv[3]
h = hashlib.sha256()
with open(f"{d}/root.img.xz", "rb") as f:
    while b := f.read(1 << 20):
        h.update(b)
m["root"].update(file="root.img.xz", sha256=h.hexdigest())
m["boot"], m["build"] = m["root"], f"test-{name}"
json.dump(m, open(f"{d}/pc.update.json", "w"))
PY
  }
  broken() {   # broken NAME COMMAND…: the same, after COMMAND in its root
    local name=$1; shift
    xz -dc -T0 "$DIR"/*-pc.root.img.xz > "$WORK/bad.img"
    mkdir -p "$WORK/bad"; sudo mount -o loop "$WORK/bad.img" "$WORK/bad"
    (cd "$WORK/bad" && sudo "$@"); sudo umount "$WORK/bad"
    xz -T0 -1 -f "$WORK/bad.img"; offer "$name" "$WORK/bad.img.xz"; rm -f "$WORK/bad.img.xz"
  }
  mkdir -p "$UPDATES"; tell_it nothing
  offer good "$(ls "$DIR"/*-pc.root.img.xz)"
  broken no-kernel rm boot/vmlinuz
  broken no-house sh -c 'printf "#!/bin/sh\nexit 1\n" > usr/local/sbin/emkay-home-start'
  (cd "$UPDATES" && exec python3 -m http.server --bind 127.0.0.1 "$WEB") > /dev/null 2>&1 & SERVER=$!
  U="http://10.0.2.2:$WEB"
  MACHINE+=(-smbios "type=11,value=io.systemd.credential.binary:systemd.extra-unit.test-update.service=$(b64 "[Unit]\nAfter=emkay-home.service\n[Service]\nStandardOutput=file:/dev/ttyS1\nStandardError=file:/dev/ttyS1\nExecStart=/bin/bash -c 'while sleep 3; do g=\$\$(curl -fs $U/go) || continue; case \$\$g in nothing|\$\$(cat /data/test-last 2>/dev/null)) continue;; esac; echo \$\$g > /data/test-last; /usr/local/sbin/emkay-home-update apply --yes --from $U/\$\$g; done'\n")")
fi
qemu-system-x86_64 "${MACHINE[@]}" -m 4096 -smp 4 "${DISKS[@]}" -monitor "unix:$WORK/monitor,server,nowait" \
  -nic "user,model=virtio-net-pci,$NET,hostfwd=tcp:127.0.0.1:$PORT-:80,hostfwd=tcp:127.0.0.1:$TLS-:443,hostfwd=tcp:127.0.0.1:$SSH-:22" \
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
says() { [ "$(cat "$WORK/serial.log" "$WORK/journal.log" | grep -ac "$1")" -ge "${2:-1}" ]; }     # says WHAT [TIMES]

if [ "$HOW" = --usb ]; then
  wait_for 300 "it asks where the house should live" step_is choose
  status
  curl -fsS -m 5 -X POST -H 'Content-Type: application/json' -d '{"disk": "vda"}' "http://127.0.0.1:$PORT/choose"
  wait_for 60 "it asks if someone is at the PC" step_is confirm
  confirm() { curl -fsS -m 5 -X POST -H 'Content-Type: application/json' -d "{\"code\": \"$1\"}" "http://127.0.0.1:$PORT/confirm"; }
  digits() { grep -a -A2 "asks for these digits" "$WORK/serial.log" | tail -1 | tr -dc 0-9; }
  has_digits() { [ "$(digits | wc -c)" = 4 ]; }
  wait_for 30 "the digits are on its screen" has_digits
  right=$(digits)
  confirm "$(printf '%04d' $(( (10#$right + 1) % 10000 )))"
  wait_for 30 "other digits are refused" sh -c 'curl -fsS "http://127.0.0.1:'"$PORT"'/status" | grep -q "\"wrong\": 1"'
  # back, and once more: this time with the power button
  confirm ""
  wait_for 60 "and one can go back" step_is choose
  curl -fsS -m 5 -X POST -H 'Content-Type: application/json' -d '{"disk": "vda"}' "http://127.0.0.1:$PORT/choose"
  wait_for 60 "asked again" step_is confirm
  sleep 3
  python3 -c 'import socket, sys, time; s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(1); s.recv(4096); s.sendall(b"system_powerdown\n"); time.sleep(1)' "$WORK/monitor"
  wait_for 30 "the PC's power button is a yes" sh -c 'curl -fsS "http://127.0.0.1:'"$PORT"'/status" | grep -qE "copying|copied"'
  wait_for 900 "it has copied itself to the PC's own disk" step_is copied
  python3 -c 'import socket, sys, time; s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(1); s.recv(4096); s.sendall(b"device_del stickdev\n"); time.sleep(1)' "$WORK/monitor"
  sleep 10
fi
wait_for 300 "the getting-ready page answers" page_or_house
wait_for 600 "the house answers, without internet" house_up
wait_for 900 "OpenVoiceOS is ready" says "OpenVoiceOS is ready"
if says "ordering cycle"; then echo "✗ services wait for each other in a ring"; grep -a "ordering cycle" "$WORK/serial.log"; exit 1; fi
[ "$HOW" = --bios ] || { says "Secure boot enabled" && echo "✓ Secure Boot is on"; }
code=$(curl -s -m 10 -o /dev/null -w '%{http_code}' -L --max-redirs 0 "http://127.0.0.1:$PORT/emkay/" || true)
echo "Emkay on the house: HTTP $code"
if (exec 3<> "/dev/tcp/127.0.0.1/$SSH"; timeout 5 head -c 4 <&3) 2>/dev/null | grep -q SSH; then echo "✗ SSH is open"; exit 1; fi
echo "✓ SSH is off"
if [ "$HOW" = --update ]; then
  api() { curl -fsSk -m 20 -H 'Content-Type: application/json' "https://127.0.0.1:$TLS$1" ${2:+-d "$2"}; }
  mine() { api /api/info | grep -q '"setup_done": true' && api /api/login '{"password": "emkay-test"}' > /dev/null; }
  api /api/setup '{"lang": "en-us", "password": "emkay-test"}' > /dev/null
  mine && echo "✓ the house is set up, with a password"
  tell_it good
  wait_for 1500 "an update is written to side B, tried, and kept" says "the house came up: side B is the one now"
  wait_for 120 "with the password it had" mine
  tell_it no-kernel
  wait_for 1500 "one that can't start: back on side B" says "the update did not come up: back on side B"
  wait_for 600 "the house is back, with its password" mine
  wait_for 600 "and ready" says "OpenVoiceOS is ready" 3
  tell_it no-house
  wait_for 1500 "one where the house doesn't come up is tried" says "the house did not come up on the new side"
  wait_for 600 "and left again: back on side B" says "the update did not come up: back on side B" 2
  wait_for 600 "the house is back, with its password" mine
  grep -aE "side [AB]|stopping the house" "$WORK/journal.log" | sort -u | tail -30
fi
grep -aE "emkay-home[a-z-]*(\[[0-9]+\])?: " "$WORK/journal.log" | grep -aE "MB left|free for|putting|answers|ready" 
