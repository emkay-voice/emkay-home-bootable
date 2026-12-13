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

Each is the distribution's own image, unchanged except for Emkay Home's
first boot: a small service that runs Emkay Home's own installer once, and a
page that shows how far it has got. Get them from the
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

1. Write `…-pc.img.xz` with [balenaEtcher](https://etcher.balena.io/) or
   Raspberry Pi Imager (**Use custom**) – to a USB stick to run it from, or
   straight to the disk the machine will use. **Everything on it is erased.**
2. Connect the PC to your router **with a cable** (Wi-Fi isn't set up on a
   PC), start it from the stick or disk (the boot menu is often F12, F11 or
   Esc). If it won't start, turn **Secure Boot** off.

For a VM: give it the image as its disk (Proxmox: `qm importdisk`), 4 GB of
memory or more, and a bigger disk than the image – the first boot grows into
all of it.

Started from a USB stick in a PC with a disk inside? The first page asks
where the house should live: on the stick, or **copied to the PC's own
disk** (everything on it is erased). After the copy, pull out the stick –
the PC restarts from its disk by itself.

## Then

On a phone or computer on the same network, open **http://emkay-home.local**.
A page shows the house getting ready: the internet, the machine, then
fetching OpenVoiceOS and Emkay Home. The first time takes a while – 10 to 30
minutes, depending on the machine and the internet. When it's done, the same
page becomes Emkay Home, and you go on from there: pair your Emkays, choose
the language.

If `emkay-home.local` isn't found (some Android phones and Windows PCs don't
know `.local` names), look up the machine's address in your router and
open that instead.

After that, Emkay Home updates the way it always does – from the house's
page, or `emkay-home update` on the machine.

## What's inside

- [`image/files/`](image/files) – what goes into the image:
  - `emkay-home-firstboot` (and its service) – on a PC started from a USB
    stick, asks whether to copy itself to the PC's own disk first; on a Pi
    without a network, opens the setup Wi-Fi; waits for the internet, grows
    the disk on a PC, and runs
    [Emkay Home's installer](https://github.com/emkay-voice/emkay-home/blob/main/install/home.sh)
    with ports 80 and 443. It tries again a minute later, and at every boot,
    until the house is up. Its log: `/var/log/emkay-home-firstboot.log`.
  - `emkay-home-setup` – the "getting ready" page on port 80, in Emkay's
    twelve languages. Just before the house starts, the installer stops it
    (`EMKAY_HOME_BEFORE_START`), and the house takes the port over.
  - The machine is called `emkay-home`. On a PC, Debian's own first-boot
    questions are skipped (nobody sees that screen), and `root` has no
    password: the house is looked after from its page.
- [`tools/customize.py`](tools/customize.py) – puts it into an image with
  `debugfs`: no root, no loop devices, no mounting.
- [`tools/build.sh`](tools/build.sh) – fetches the distribution's image,
  checks its checksum, customises it, compresses it.
- [`tools/test-pc.sh`](tools/test-pc.sh) – boots the PC image in QEMU and
  checks its first boot from outside, as a browser would.

Built and published only by [GitHub Actions](.github/workflows/build.yml).
Build one yourself:

```sh
tools/build.sh pc          # or: pi   -> out/emkay-home-dev-….img.xz
tools/test-pc.sh out/emkay-home-dev-pc.img.xz
```

## Questions and ideas

Ask, share an idea or show what you made in [Emkay Home Help](https://github.com/orgs/emkay-voice/discussions/categories/emkay-home-help) in Emkay's discussions – reading needs no account. Something that doesn't work goes in this repo's [issues](https://github.com/emkay-voice/emkay-home-bootable/issues).

## License

Apache-2.0. Raspberry Pi OS and Debian come under their own licenses.
