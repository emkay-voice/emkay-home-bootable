#!/bin/bash
# Runs inside the image while it is built (tools/build.sh): what the house
# needs is put in, so the machine fetches nothing when it starts.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
B=/tmp/build
step() { echo; echo "--- $*"; }

step "Debian's packages"
# first: the initramfs is made for the disk it will start from
if [ "$KIND" = pc ]; then
	printf 'LABEL=home-a / ext4 defaults,noatime 0 1\nLABEL=HOMEESP /boot/efi vfat defaults,umask=0077 0 2\n' > /etc/fstab
else
	printf 'proc /proc proc defaults 0 0\nPARTUUID=%s-01 /boot/firmware vfat defaults 0 2\nPARTUUID=%s-03 / ext4 defaults,noatime 0 1\n' \
		"$DISKID" "$DISKID" > /etc/fstab
fi
# firmware for network cards is in non-free-firmware
sed -i -E 's/^(Components: main)$/\1 non-free-firmware/' /etc/apt/sources.list.d/*.sources 2>/dev/null || true
cat /etc/apt/sources.list.d/*.sources /etc/apt/sources.list 2>/dev/null || true
apt-get update -q
apt-get upgrade -y -q
apt-get install -y -q --no-install-recommends \
	avahi-daemon libnss-mdns openssh-server sudo curl ca-certificates fdisk dosfstools e2fsprogs xz-utils python3 qrencode \
	network-manager wpasupplicant iw rfkill wireless-regdb dnsmasq-base
if [ "$KIND" = pc ]; then
	# the cable is systemd-networkd's, as Debian's image has it
	printf '[keyfile]\nunmanaged-devices=*,except:type:wifi\n' > /etc/NetworkManager/conf.d/10-emkay-home.conf
	apt-get install -y -q --no-install-recommends \
		firmware-iwlwifi firmware-realtek firmware-atheros firmware-mediatek firmware-misc-nonfree firmware-brcm80211
else
	apt-get install -y -q --no-install-recommends rpi-eeprom
fi
systemctl disable NetworkManager-wait-online.service || true

step "Docker"
# (its script would take our VERSION for Docker's)
curl -fsSL https://get.docker.com | env -u VERSION sh
apt-get clean

step "Emkay Home"
D=/opt/emkay-home
mkdir -p $D/compose $D/caddy $D/bin
cp $B/home/compose/*.yml $B/home/compose/.env.example $D/compose/
cp $B/home/caddy/Caddyfile $D/caddy/
cp $B/home/install/home.sh $B/home/install/emkay-home $D/bin/
sed "s|@DIR@|$D|" $D/bin/emkay-home > /usr/local/bin/emkay-home; chmod 755 /usr/local/bin/emkay-home
sed -e "s|^TZ=.*|TZ=UTC|" -e "s|^HTTP_PORT=.*|HTTP_PORT=80|" -e "s|^HTTPS_PORT=.*|HTTPS_PORT=443|" \
	-e "s|^OVOS_VERSION=.*|OVOS_VERSION=$OVOS_VERSION|" -e "s|^EMKAY_HOME_VERSION=.*|EMKAY_HOME_VERSION=$TAG|" \
	$D/compose/.env.example > $D/compose/.env
cp $D/compose/.env $D/compose/.env.image      # what you change in .env comes along in an update
mkdir -p /etc/emkay-home
printf '# Written when this image was built (emkay-home-bootable).\nIMAGE=%s\nVERSION=%s\nBUILD=%s\nEMKAY_HOME=%s\nSIDE_MIB=%s\nDISKID=%s\n' \
	"$KIND" "$VERSION" "$BUILD" "$HOME_SHA" "$SIDE_MIB" "$DISKID" > /etc/emkay-home/image.conf

step "The house's containers"
# Docker as it runs on the machine, only for this, with no network of its own.
# /etc/docker/daemon.json: its overlay2 store keeps each layer unpacked only;
# containerd's keeps it packed too, and the image would be 900 MB bigger
containerd > /tmp/containerd.log 2>&1 & C=$!
for _ in $(seq 30); do [ -S /run/containerd/containerd.sock ] && break; sleep 1; done
dockerd --containerd=/run/containerd/containerd.sock --pidfile=/run/dockerd.pid --bridge=none --iptables=false --ip6tables=false \
	> /tmp/dockerd.log 2>&1 & P=$!
for _ in $(seq 60); do docker info > /dev/null 2>&1 && break; sleep 1; done
docker info --format '{{.Driver}} {{.DriverStatus}}' || { tail -40 /tmp/dockerd.log /tmp/containerd.log; exit 1; }
DC="docker compose --project-directory $D/compose -f $D/compose/docker-compose.yml"
$DC pull -q
docker image ls
# what exactly went in
docker image ls --digests --format '{{.Repository}}:{{.Tag}} {{.Digest}}' | sort > /etc/emkay-home/images.txt
for i in $($DC config --images | sort -u); do docker image inspect "$i" > /dev/null || { echo "missing: $i"; exit 1; }; done
kill $P; wait $P || true; kill $C; wait $C || true
rm -f /tmp/dockerd.log /tmp/containerd.log
du -sh /var/lib/docker /var/lib/containerd

step "The user, the name"
# Raspberry Pi OS makes its first user at the first start; this image has its own.
# (One made in Raspberry Pi Imager is there too.)
for u in pi rpi-first-boot-wizard; do id "$u" >/dev/null 2>&1 && userdel -r "$u" 2>/dev/null || true; done
systemctl mask userconfig.service 2>/dev/null || true
rm -f /etc/ssh/sshd_config.d/rename_user.conf /etc/systemd/system/getty@tty1.service.d/autologin.conf
useradd -m -u 1000 -s /bin/bash -c "Emkay" -G sudo,adm emkay
echo "emkay:emkay" | chpasswd
chage -d 0 emkay          # the first login asks for a password of your own
systemctl disable ssh.service ssh.socket 2>/dev/null || true
rm -f /etc/ssh/ssh_host_*
echo emkay-home > /etc/hostname
sed -i '/^127\.0\.1\.1/d' /etc/hosts; printf '127.0.1.1\temkay-home\n' >> /etc/hosts
: > /etc/machine-id; rm -f /var/lib/dbus/machine-id
# Debian's own first-boot questions would wait on a screen nobody looks at
ln -sf /dev/null /etc/systemd/system/systemd-firstboot.service

step "Starting"
systemctl enable avahi-daemon docker containerd emkay-home-page emkay-home-where emkay-home-wifi emkay-home-data emkay-home \
	emkay-home-hostkeys emkay-home-confirm emkay-home-update.path emkay-home-screen.timer
# services that wait for each other in a ring: systemd starts anyway, without one of them
if systemd-analyze verify --man=no multi-user.target 2>&1 | grep -i "ordering cycle"; then exit 1; fi
if [ "$KIND" = pi ]; then
	F=/boot/firmware
	# the side's own root; no "resize": the first start divides the disk instead
	sed -i -E "s/root=PARTUUID=[0-9a-f]+-[0-9]+/root=PARTUUID=$DISKID-03/; s/ resize( |\$)/\1/" $F/cmdline.txt
	grep -q "root=PARTUUID=$DISKID-03" $F/cmdline.txt || { echo "cmdline.txt: $(cat $F/cmdline.txt)"; exit 1; }
	# containers' memory is counted (docker stats), which a Pi has off
	grep -q cgroup_enable=memory $F/cmdline.txt || sed -i 's/$/ cgroup_enable=memory/' $F/cmdline.txt
	cat $F/cmdline.txt
	exit 0
fi
# GRUB finds the side's own kernel by these names, whatever version it is
ln -sf "$(basename "$(ls /boot/vmlinuz-* | sort -V | tail -1)")" /boot/vmlinuz
ln -sf "$(basename "$(ls /boot/initrd.img-* | sort -V | tail -1)")" /boot/initrd.img
ls -l /boot
E=/boot/efi/emkay-home; mkdir -p $E
cp /usr/share/emkay-home/grub.cfg $E/grub.cfg
grub-editenv $E/grubenv create
grub-editenv $E/grubenv set side=a
printf 'configfile /emkay-home/grub.cfg\n' > /boot/efi/EFI/debian/grub.cfg
