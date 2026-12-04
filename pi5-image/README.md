# Raspberry Pi 5 SD-card image

`../build-pi5-image.sh` builds a complete Raspberry Pi 5 image from this tree:

- Raspberry Pi OS Lite (arm64, Debian trixie), pinned in [`base.conf`](base.conf)
- the realtime kernel from `rtkernel/` (default variant `6.12.90-nohzfull-rt+`),
  with its CPU isolation arguments added to `cmdline.txt`, and its own device
  trees and overlays on the boot partition. The base image's Raspberry Pi
  kernel stays installed, and its `z50-raspi-firmware` hook copies its device
  trees over the realtime kernel's whenever it is upgraded; the image adds
  [`zz-statusbar-rtkernel`](zz-statusbar-rtkernel), a hook that runs after it
  and puts the realtime kernel's back. The build checks them byte for byte.
- linuxptp4avb (ptp4l as `gptp.service`, grandmaster capable)
- the statusbar runtime packages: core, crypto, audio, avb, avb-wireshark and
  atdecc-control (the `-dev` packages stay out)
- the tools in [`packages.txt`](packages.txt)

At first boot `gptp.service` starts, and so does the AVB entity chosen with
`--entity` (default `tone-generator`; `none` for no entity), run by
`statusbar-avb-node.service`. The tone generator runs with its packaged
`/etc/statusbar-avb/tone-generator.toml`: eth0, AAF + CRF, and an entity ID
derived from the card's MAC address, so every card is a distinct entity without
further setup.

On a running card, `statusbar-avb-entity list` shows the kinds installed and
`sudo statusbar-avb-entity set <kind>` switches to another one. Editing
`/etc/statusbar-avb/node.conf` and restarting `statusbar-avb-node.service` does
the same.

## Build

    ./build-pi5-image.sh

Needs podman. The first run builds every package and the kernel and takes a
while; later runs rebuild only what changed. The result lands in
`image-output/`:

    statusbar-pi5-<version>-<UTC time>.img.xz
    statusbar-pi5-<version>-<UTC time>.img.xz.sha256
    statusbar-pi5-<version>-<UTC time>.manifest.txt

The manifest names the base image, the kernel, the commit of every source tree
and the version of every package in the image.

| Option | Meaning |
| --- | --- |
| `--kernel <variant>` | another `rtkernel/variants/` entry |
| `--entity <kind>` | the AVB entity the card runs: a kind from `statusbar-avb-entity list`, or `none` (default `tone-generator`) |
| `--debs <dir>` | take the statusbar packages from `<dir>` (for example a CI run's) instead of building them |
| `--skip-build` | build nothing; use `deb-output/` and the kernel already in `rtkernel/variants/<variant>/out/` |
| `--grow <size>` | space added to the root filesystem (default `2G`) |
| `--output <dir>` | where the image goes (default `image-output/`) |

The image is assembled in a privileged container, because it loop-mounts the
image's partitions. On a Mac that container runs on the podman machine's root
connection (`podman-machine-default-root`), so the machine itself can stay
rootless. On Linux, run the script as root. The image's programs run in a
chroot during the build, so the container is arm64: native on an arm64 host,
and through qemu-user binfmt on any other.

## Write a card

With Raspberry Pi Imager: choose "Use custom", pick the `.img.xz`, and set the
user, hostname, SSH key and Wi-Fi in its settings. Imager writes those into
the image's cloud-init files, and they apply at first boot. The image itself
holds no user, password or key.

Or with `dd` (check the device name first):

    xzcat statusbar-pi5-....img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress

The root filesystem grows to fill the card at first boot.

## Not in the image

Anything that belongs to one site: NTP servers (chrony uses the Debian pool
until configured), tunnels, and saved entity state. Configure those per node.

## Change the base image

Update the three lines of `base.conf` together: the URL, its published sha256,
and the name. The script refuses a download whose sha256 does not match.
