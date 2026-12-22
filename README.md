<p align="center"><img src="image/files/usr/local/share/emkay-home-setup/icon.svg" alt="Emkay Home" width="120"></p>

<h1 align="center">emkay-home-bootable</h1>

<p align="center"><b>Emkay Home, ready to write to an SD card, a USB stick or a disk.</b><br>
Start the machine, open <code>emkay-home.local</code>, and it becomes your house.</p>

<p align="center">
  <a href="https://github.com/emkay-voice/emkay-home-bootable/releases"><img src="https://img.shields.io/github/v/release/emkay-voice/emkay-home-bootable?include_prereleases&label=release" alt="Release"></a>
  <a href="https://github.com/emkay-voice/emkay-home-bootable/actions/workflows/build.yml"><img src="https://github.com/emkay-voice/emkay-home-bootable/actions/workflows/build.yml/badge.svg" alt="build"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-blue" alt="Apache-2.0"></a>
</p>

> **Early alpha**, like [Emkay Home](https://github.com/emkay-voice/emkay-home) itself.

[Emkay Home](https://github.com/emkay-voice/emkay-home) is the house's
OpenVoiceOS: the Emkays in your home are its satellites, and it can run your
lights and heat too. It is set up with one line in a terminal – these images
are for those who would rather not open one. Everything stays in the house;
nothing here is hosted by anyone.

| Image | For |
|---|---|
| `emkay-home-<version>-raspberry-pi.img.xz` | a **Raspberry Pi 4 or 5** – Raspberry Pi OS Lite (64-bit) |
| `emkay-home-<version>-pc.img.xz` | an **old PC**, a mini PC or a **VM** (Proxmox, VirtualBox …) – Debian 13, BIOS and UEFI |

The PC image has everything in it: Debian, Docker, OpenVoiceOS with the house's
skills, Emkay Home and Emkay itself. It fetches nothing when it starts, and it
starts without internet too. Only a language's speech in the house is fetched, the
first time you choose it.

The Raspberry Pi image still fetches the house the first time it starts. It is
being made the same way.

Get them from the
[releases](https://github.com/emkay-voice/emkay-home-bootable/releases), with
`SHA256SUMS.txt` to check them against.

## Raspberry Pi

1. Open [Raspberry Pi Imager](https://www.raspberrypi.com/software/), choose
   your Pi, then **Operating system → Use custom** and the
   `…-raspberry-pi.img.xz` you downloaded, and your SD card (or USB SSD).
2. When Imager asks about **OS customisation**, set your Wi-Fi (or use a
   cable), a user and password, and your time zone. Leave the hostname as
   **emkay-home** – that is the address you'll open.
   Forgot the Wi-Fi? Then the Pi opens a Wi-Fi of its own, **Emkay Home
   setup**: join it with your phone, and its sign-in page lets you pick your
   own Wi-Fi.
3. Put the card in the Pi and turn it on.

## PC or VM

You need a 64-bit PC with 4 GB of memory and a disk or USB stick of **32 GB or
more**. On a smaller one (16 GB) the house runs, but it can't be updated.

1. Write `…-pc.img.xz` with [balenaEtcher](https://etcher.balena.io/) or
   Raspberry Pi Imager (**Use custom**) – to a USB stick to run it from, or
   straight to the disk the machine will use. **Everything on it is erased.**
2. Connect the PC to your router **with a cable** (Wi-Fi can't be set up on a
   PC yet), and start it from the stick or disk (the boot menu is often F12, F11
   or Esc). Secure Boot can stay on. An old PC with a BIOS works too.

For a VM: give it the image as its disk (Proxmox: `qm importdisk`), 4 GB of
memory or more, and make the disk 32 GB or more before the first start. Later is
too late: the disk is divided then.

Started from a USB stick in a PC with a disk of 32 GB or more inside? The first
page asks where the house should live: on the stick, or **copied to the PC's own
disk** (everything on it is erased). After the copy, pull out the stick – the PC
restarts from its disk by itself.

## Then

On a phone or computer on the same network, open **http://emkay-home.local**.
A page shows the house getting ready, and becomes Emkay Home when it is. On a PC
that takes a few minutes. On a Raspberry Pi the first time takes 10 to 30, as it
fetches OpenVoiceOS and Emkay Home. You go on from there: pair your Emkays, choose
the language.

If `emkay-home.local` isn't found (some Android phones and Windows PCs don't
know `.local` names), look up the machine's address in your router and
open that instead.

## Updates

**Not there yet on the PC image.** It is being built, and there will be no release
of this image before it is in. This is how it will work:

- **The whole image is updated at once**: Debian, Docker, OpenVoiceOS, the skills
  and Emkay Home, as they were tested together. `emkay-home update` isn't used
  on these machines.
- **There is a way back.** The disk has two sides. An update is written to the one
  that isn't in use, and started once, on trial. If the house comes up, that side is
  the one from then on. If not, the next start is the old side again.
- **What is yours stays**: the paired Emkays, the certificate, the password, your
  settings, downloaded speech and your music are on a partition of their own that no
  update writes over. Skills you fetched from the store are installed again.
- **What doesn't come along**: packages you installed on the machine yourself with
  `apt`, and Python packages from Emkay Terminal that aren't skills or plugins.

On a Raspberry Pi, `emkay-home update` on the machine updates the house as before.

## Logging in on the machine

You don't need to: the house is looked after from its page. If you want to anyway,
the PC image has a user `emkay` with the password `emkay`, on the machine's own
screen and keyboard. The first login asks you for a new one. SSH is off until you
turn it on with `sudo systemctl enable --now ssh`. On a Raspberry Pi it is the user
you made in Imager.

## What's inside

**The PC image**

- [`pins.env`](pins.env) – which Emkay Home goes in: a commit, and the containers
  made from it.
- [`tools/build-pc.sh`](tools/build-pc.sh) – fetches Debian's image and checks it,
  lays out the disk, and runs [`chroot/setup.sh`](chroot/setup.sh) inside it, which
  puts everything in.
- [`rootfs/`](rootfs) – what is ours in the system: `emkay-home-where` (the stick, or
  the PC's own disk?), `emkay-home-data` (makes the second side and the partition for
  what is yours, at the first start), `emkay-home-start` (the house, from the containers
  in the image), and GRUB's choice of side.
- [`tools/test-pc.sh`](tools/test-pc.sh) – starts the image in QEMU with no internet:
  with Secure Boot, with a BIOS, and from a USB stick.
- On the machine: `/etc/emkay-home/image.conf` says which image it is, and
  `images.txt` beside it exactly which containers. The log: `journalctl -u emkay-home`.

**The Raspberry Pi image**

- [`image/files/`](image/files) – a first boot that runs
  [Emkay Home's installer](https://github.com/emkay-voice/emkay-home/blob/main/install/home.sh),
  the setup Wi-Fi, and the "getting ready" page (the PC's too). Its log:
  `/var/log/emkay-home-firstboot.log`.
- [`tools/build.sh`](tools/build.sh) and [`tools/customize.py`](tools/customize.py) – put
  it into Raspberry Pi OS' own image, without root.

Built and published only by [GitHub Actions](.github/workflows/build.yml).
Build one yourself:

```sh
sudo tools/build-pc.sh                                # -> out/emkay-home-dev-pc.img.xz
tools/test-pc.sh out/emkay-home-dev-pc.img.xz         # or: --bios, --usb
tools/build.sh pi                                     # -> out/emkay-home-dev-raspberry-pi.img.xz
```

## Questions and ideas

Ask, share an idea or show what you made in [Emkay Home Help](https://github.com/orgs/emkay-voice/discussions/categories/emkay-home-help) in Emkay's discussions – reading needs no account. Something that doesn't work goes in this repo's [issues](https://github.com/emkay-voice/emkay-home-bootable/issues).

## License

Apache-2.0. Raspberry Pi OS and Debian come under their own licenses.
