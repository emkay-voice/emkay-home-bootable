<p align="center"><img src="rootfs/usr/local/share/emkay-home-setup/icon.svg" alt="Emkay Home" width="120"></p>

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

Everything is in them: the system, Docker, OpenVoiceOS with the house's skills,
Emkay Home and Emkay itself. Nothing is fetched when the machine starts, and it
starts without internet too. Only a language's speech in the house is fetched, the
first time you choose it.

Get them from the
[releases](https://github.com/emkay-voice/emkay-home-bootable/releases), with
`SHA256SUMS.txt` to check them against.

## Raspberry Pi

You need a Raspberry Pi 4 or 5 with 4 GB of memory, and an SD card or USB SSD of
**32 GB or more**. On a smaller one (16 GB) the house runs, but it can't be updated.

1. Open [Raspberry Pi Imager](https://www.raspberrypi.com/software/), choose
   your Pi, then **Operating system → Use custom** and the
   `…-raspberry-pi.img.xz` you downloaded, and your SD card (or USB SSD).
2. When Imager asks about **OS customisation**, set your Wi-Fi (or use a
   cable) and your time zone. Leave the hostname as **emkay-home** – that is the
   address you'll open.
3. Put the card in the Pi and turn it on.

## PC or VM

You need a 64-bit PC with 4 GB of memory and a disk or USB stick of **32 GB or
more**. On a smaller one (16 GB) the house runs, but it can't be updated.

1. Write `…-pc.img.xz` with [balenaEtcher](https://etcher.balena.io/) or
   Raspberry Pi Imager (**Use custom**) – to a USB stick to run it from, or
   straight to the disk the machine will use. **Everything on it is erased.**
2. Connect the PC to your router with a cable (or see Wi-Fi below), and start it
   from the stick or disk (the boot menu is often F12, F11 or Esc). Secure Boot
   can stay on. An old PC with a BIOS works too.

For a VM: give it the image as its disk (Proxmox: `qm importdisk`), 4 GB of
memory or more, and make the disk 32 GB or more before the first start. Later is
too late: the disk is divided then.

Started from a USB stick in a PC with a disk of 32 GB or more inside? The first
page asks where the house should live: on the stick, or **copied to the PC's own
disk**. Everything on that is erased, so someone must be at the PC to say yes: with four
digits from its screen or, without a screen, a short press on its power button. After the copy, pull out the stick – the PC
restarts from its disk by itself.

## Wi-Fi

No cable, and no Wi-Fi set in Imager? After a minute the machine opens a Wi-Fi of
its own, **Emkay Home setup**. Join it with your phone, and its sign-in page lets you
pick your own Wi-Fi. On a PC this takes a Wi-Fi card that can open a network; one that
can't needs the cable. *This is new on a PC, and not tried on many cards yet.*

## Then

On a phone or computer on the same network, open **http://emkay-home.local**.
A page shows the house getting ready, and becomes Emkay Home when it is – a few
minutes the first time. You go on from there: pair your Emkays, choose
the language.

If `emkay-home.local` isn't found (some Android phones and Windows PCs don't
know `.local` names), look up the machine's address in your router and
open that instead.

## Updates

On the house's page, under **Updates**: *Look for a newer one*, and *Update the
house*. Or on the machine: `sudo emkay-home-update apply`. Nothing is updated without
you asking for it.

- **The whole image is updated at once**: Debian, Docker, OpenVoiceOS, the skills
  and Emkay Home, as they were tested together. The house runs while the new image
  is fetched and written, and is away for a few minutes when it starts.
- **There is a way back.** The disk has two sides. An update is written to the one
  that isn't in use, and started once, on trial. If the house comes up, that side is
  the one from then on. If not, the machine goes back to the old side by itself, with
  the settings, skills and pairings as they were before.
- **What is yours stays**: the paired Emkays, the certificate, the password, your
  settings, downloaded speech and your music are on a partition of their own that no
  update writes over. Skills you fetched from the store are installed again.
- **What doesn't come along**: packages you installed on the machine yourself with
  `apt`, and Python packages from Emkay Terminal that aren't skills or plugins.

## Logging in on the machine

You don't need to: the house is looked after from its page. If you want to anyway,
there is a user `emkay` with the password `emkay`, on the machine's own screen and
keyboard. The first login asks you for a new one. SSH is off until you
turn it on with `sudo systemctl enable --now ssh`, or in Raspberry Pi Imager.

## What's inside

- [`pins.env`](pins.env) – what goes in: Emkay Home's commit, and the containers made
  from it.
- [`tools/build.sh`](tools/build.sh) – fetches Debian's or Raspberry Pi OS' image and
  checks it, lays out the disk, and runs [`chroot/setup.sh`](chroot/setup.sh) inside it,
  which puts everything in.
- [`rootfs/`](rootfs) – what is ours in the system:
  - `emkay-home-where` – started from a stick: stay there, or the PC's own disk?
  - `emkay-home-in-the-room` – is someone at the PC, before its disk is erased?
  - `emkay-home-screen` – the address and a QR code on a screen, if there is one.
  - `emkay-home-wifi` – no network: the setup Wi-Fi.
  - `emkay-home-data` – at the first start, the second side and the partition for what
    is yours.
  - `emkay-home-start` – the house, from the containers in the image.
  - `emkay-home-update` – the updates. How one is fetched, checked and written is
    [emkay-bootable](https://github.com/emkay-voice/emkay-bootable)'s.
  - the "getting ready" page on port 80, until the house takes it over.
- [`tools/test-pc.sh`](tools/test-pc.sh) – starts the PC image in QEMU with no internet:
  with Secure Boot, with a BIOS, and from a USB stick. And updates it: once well, and
  with two broken updates it must come back from.
- [`tools/test-pi.sh`](tools/test-pi.sh) – starts the Raspberry Pi image in a container,
  without a network.
- On the machine: `/etc/emkay-home/image.conf` says which image it is, and `images.txt`
  beside it exactly which containers. The logs: `journalctl -u emkay-home`, and
  `/data/emkay-home/update.log`.

Built and published only by [GitHub Actions](.github/workflows/build.yml).
Build one yourself:

```sh
sudo tools/build.sh pc       # on a PC      -> out/emkay-home-dev-pc.img.xz
sudo tools/build.sh pi       # on 64-bit Arm -> out/emkay-home-dev-raspberry-pi.img.xz
tools/test-pc.sh out/emkay-home-dev-pc.img.xz         # or: --bios, --usb, --update
```

## Questions and ideas

Ask, share an idea or show what you made in [Emkay Home Help](https://github.com/orgs/emkay-voice/discussions/categories/emkay-home-help) in Emkay's discussions – reading needs no account. Something that doesn't work goes in this repo's [issues](https://github.com/emkay-voice/emkay-home-bootable/issues).

## License

Apache-2.0. Raspberry Pi OS and Debian come under their own licenses.
