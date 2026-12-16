# Raspberry Pi 5 SD-card image

`../scripts/build-pi5-image.sh` builds a complete Raspberry Pi 5 image from this tree:

- Raspberry Pi OS Lite (arm64, Debian trixie), pinned in [`base.conf`](base.conf)
- the realtime kernel from `rtkernel/` (default variant `6.12.90-nohzfull-rt+`),
  with its CPU isolation arguments added to `cmdline.txt`, and its own device
  trees and overlays on the boot partition. The base image's Raspberry Pi
  kernel stays installed, and its `z50-raspi-firmware` hook copies its device
  trees over the realtime kernel's whenever it is upgraded; the image adds
  [`zz-statusbar-rtkernel`](zz-statusbar-rtkernel), a hook that runs after it
  and puts the realtime kernel's back. The build checks them byte for byte.
- linuxptp4avb (ptp4l as `gptp.service`, grandmaster capable), with the
  statusbar variant of Debian's linuxptp package that it depends on; the
  linuxptp4avb build makes both
- the statusbar runtime packages: core, crypto, audio, avb, avb-wireshark and
  atdecc-control (the `-dev` packages stay out). atdecc-control is its own
  repository, not a submodule; the script clones it beside the submodules,
  from the same server as the umbrella, when it is missing
- the tools in [`packages.txt`](packages.txt)

At first boot `gptp.service` starts, and so does the AVB entity chosen with
`--entity` (default `tone-generator`; `none` for no entity), run by
`statusbar-avb-node.service`. The tone generator runs with its packaged
`/etc/statusbar-avb/tone-generator.toml`: eth0, AAF + CRF, and an entity ID
derived from the card's MAC address, so every card is a distinct entity without
further setup.

The card names itself at first boot: a card still called `raspberrypi` becomes
`<prefix>-<N>`, N being the low three bytes of eth0's MAC address as a decimal
number (`88:a2:9e:82:83:00` gives `statusbar-aaf-bridge-8553216`). The prefix
follows the entity kind (`statusbar-aaf-bridge` for both bridges) or
`--hostname-prefix`. The AVB entity takes the hostname as its entity name. A
hostname set through cloud-init is kept. To find a card's name: any AVB
controller lists it (it is the entity name), a Bonjour browser shows it, a
router's DHCP client list shows it, and the console login screen on a display
shows it with eth0's addresses.

eth0 asks for an IPv4 address by DHCP and takes an IPv4 link-local one
(169.254/16) while no DHCP server answers, as on a cable straight to a
computer; IPv6 comes by router advertisement or DHCPv6, beside its link-local
address. avahi publishes `<hostname>.local`, the web control surface
(`_http._tcp`) and, on an image with a user, SSH (`_ssh._tcp`). The netplan
configuration is `network-config` on the boot partition, which cloud-init
applies at first boot; edit it there before then to change it. Wi-Fi is off
until that file or `--wifi-ssid` names a network ([With Wi-Fi](#with-wi-fi)).
The link-local fallback and the endless DHCP wait are
NetworkManager defaults for eth0 in
`/etc/NetworkManager/conf.d/50-statusbar-eth0.conf`: NetworkManager saves
the connection back to netplan, which cannot say "fallback", so a netplan
setting for it would be lost.

On a network with no DHCP server and no router, eth0 stays on its link-local
addresses and never counts as fully connected, so
`NetworkManager-wait-online.service` gives up after its 60 seconds. A
drop-in,
`/etc/systemd/system/NetworkManager-wait-online.service.d/50-statusbar.conf`,
counts that as success, so the system does not show as degraded. The AVB
services and the web control surface do not wait for it.

The web control surface, `statusbar-widget-bridge.service`, is an ATDECC
controller on eth0 with a browser front end on port 80, at
`http://<hostname>.local/`: every entity it discovers, with its controls,
selectors, matrices and gPTP state. Its ATDECC messages go out on eth0 alone;
its pages answer on every interface, so with Wi-Fi on, a browser on the Wi-Fi
network uses them while the AVB network stays on the cable. It answers on
IPv4 and IPv6, link-local addresses included, so a computer on a cable
straight to the card reaches it with no DHCP server. It asks for no login:
anyone who can reach port 80 can change the controls.

On a running card, `statusbar-avb-entity list` shows the kinds installed and
`sudo statusbar-avb-entity set <kind>` switches to another one. Editing
`/etc/statusbar-avb/node.conf` and restarting `statusbar-avb-node.service` does
the same.

## Build

    ./scripts/build-pi5-image.sh

Needs podman. The first run builds every package and the kernel and takes a
while; later runs rebuild only what changed. The result lands in
`image-output/`:

    statusbar-pi5-<version>-<UTC time>.img.xz
    statusbar-pi5-<version>-<UTC time>.img.xz.sha256
    statusbar-pi5-<version>-<UTC time>.manifest.txt

(`-wifi` or `-template` follows the version for an image built with
`--wifi-ssid` or `--template`.)

The manifest names the base image, the kernel, the version of every package in
the image, and the commit of every source tree the run built packages from.
A package taken ready-made (`--debs`, `--skip-build`) carries no commit, so the
manifest names where it came from instead of a tree that may have moved since.

| Option | Meaning |
| --- | --- |
| `--kernel <variant>` | another `rtkernel/variants/` entry |
| `--entity <kind>` | the AVB entity the card runs: a kind from `statusbar-avb-entity list` (`audio-io`, `audio-aaf`, `audio-tones-aaf`, `tones`, `tone-generator`, `am824-aaf-bridge`), or `none` (default `tone-generator`) |
| `--debs <dir>` | take the statusbar packages from `<dir>` (for example a CI run's) instead of building them |
| `--skip-build` | build nothing; use `deb-output/` and the kernel already in `rtkernel/variants/<variant>/out/` |
| `--hostname-prefix <p>` | the card names itself `<p>-<N>` (default from the entity kind) |
| `--user <name>` | a user made at first boot, with sudo; turns SSH on |
| `--ssh-key <file>` | the user's public key(s) (with `--user`) |
| `--password <pw>` | the user's password, stored hashed; allows password logins over SSH (with `--user`) |
| `--wifi-ssid <name>` | join this Wi-Fi network from the first boot |
| `--wifi-country <CC>` | the two-letter country the radio is used in, such as `US` (needed with `--wifi-ssid`) |
| `--wifi-password-file <file>` | the network's password, the file's first line; without it the script asks (with `--wifi-ssid`) |
| `--template` | an image to hand to someone else: no user, key or Wi-Fi network in it, and files on the boot partition to fill in |
| `--mac-model` | with `--entity am824-aaf-bridge`: the bridge's Mac-compatible model, a static audio map on its AM824 input so a Mac can send it audio (not strictly Milan; the AAF input stays Milan) |
| `--no-web-ui` | leave out the web control surface |
| `--grow <size>` | space added to the root filesystem (default `2G`) |
| `--output <dir>` | where the image goes (default `image-output/`) |

The image is assembled in a privileged container, because it loop-mounts the
image's partitions. On a Mac that container runs on the podman machine's root
connection (`podman-machine-default-root`), so the machine itself can stay
rootless. On Linux the script runs podman through sudo for that one step when
it is not run as root: it asks for the sudo password at the start, before
anything is built, and the builds themselves stay the caller's. With no sudo,
run it as root, or name a podman connection that runs as root in
`CONTAINER_CONNECTION`. The image's programs run in a
chroot during the build, so the container is arm64: native on an arm64 host,
and through qemu-user binfmt on any other.

## Command lines

One line builds one image. Run them from the top of this repository.

### By entity

| The card boots as | Command |
| --- | --- |
| a tone generator: a talker with an AAF and a CRF stream, eight tones (the default) | `./scripts/build-pi5-image.sh` |
| the Milan audio entity, an AAF and a CRF stream each way, with the model the Milan tests ran on | `./scripts/build-pi5-image.sh --entity audio-aaf` |
| that entity for a conformance test, with no controller on the card | `./scripts/build-pi5-image.sh --entity audio-aaf --no-web-ui` |
| the Milan audio entity whose eight tones each have a frequency and a gain control | `./scripts/build-pi5-image.sh --entity audio-tones-aaf` |
| the tones entity: the same model and controls, its two AAF inputs mixed into its tones, for a card with no audio of its own | `./scripts/build-pi5-image.sh --entity tones` |
| the audio entity with AM824, AAF and CRF streams (IEEE 1722.1, not a Milan device) | `./scripts/build-pi5-image.sh --entity audio-io` |
| the AM824 to AAF bridge | `./scripts/build-pi5-image.sh --entity am824-aaf-bridge` |
| the bridge with the model a Mac can send audio to | `./scripts/build-pi5-image.sh --entity am824-aaf-bridge --mac-model` |
| no entity: gPTP, the tools and the web control surface, a kind to be chosen on the card | `./scripts/build-pi5-image.sh --entity none` |

The kinds are those of `statusbar-avb-entity list` in the avb package, each
with its configuration file in `/etc/statusbar-avb/`. `audio-aaf`,
`audio-tones-aaf` and `tones` are Milan devices as shipped. Another kind
becomes one on the card: add

    [entity]
    milan = true

to its file there and restart `statusbar-avb-node.service`.

Every image has the web control surface unless `--no-web-ui` leaves it out.
It is an ATDECC controller on the card itself, registered with the card's
own entity like any other controller, so leave it out of an image that goes
to a conformance tester.

### With a login

An image holds no user unless one is asked for. Add to any line above:

    --user admin --ssh-key ~/.ssh/id_ed25519.pub       # SSH with a key
    --user admin --password 'a password'               # SSH and the console with a password
    --user admin --ssh-key ~/.ssh/id_ed25519.pub --password 'a password'

The user has sudo. For example, the tones entity with a login:

    ./scripts/build-pi5-image.sh --entity audio-tones-aaf --user admin --ssh-key ~/.ssh/id_ed25519.pub

### With Wi-Fi

    ./scripts/build-pi5-image.sh --entity audio-tones-aaf --user admin --ssh-key ~/.ssh/id_ed25519.pub \
        --wifi-ssid 'My Network' --wifi-country US

The script asks for the network's password, or reads the first line of
`--wifi-password-file <file>`. The card joins the network at its first boot,
with nothing to edit. Then, from a computer on that network:

- `http://<hostname>.local/` is the web control surface;
- `ssh admin@<hostname>.local` logs in;
- `dns-sd -B _http._tcp` (macOS) or `avahi-browse -rt _http._tcp` (Linux)
  finds the card's name.

gPTP, the AVB streams and every ATDECC message stay on eth0.

Keep such an image private. The boot partition holds the key WPA makes from
the password and the network's name: the password cannot be read back from it
directly, but the key joins that network. The image's name has `-wifi` in it
and only its owner can read the file. Anyone on the Wi-Fi network can use the
web control surface; `--no-web-ui` leaves it out.

The network must accept WPA2 with a password, which a mixed WPA2 and WPA3
network does. WPA3 alone, a network with no password, one that hides its name,
and one with user names (WPA Enterprise) are not covered.

A card written from an image without Wi-Fi can be given it by hand, before its
first boot: `network-config` on its boot partition has the lines to turn on and
says how. The country (`regulatory-domain:`) is needed: Raspberry Pi OS keeps
the radio off until one is set, and its netplan sets the one that file names.
The password itself is then on the card, in that file and in
`/var/log/cloud-init.log` among others.

### To hand to someone else

    ./scripts/build-pi5-image.sh --entity audio-tones-aaf --template

An image with no user, SSH key or Wi-Fi network in it. The next person writes
the card, fills in `user-data` (a login, a name) and `network-config` (Wi-Fi) on
its boot partition, and boots it; the files say how, step by step. SSH is on
and takes keys only, so nobody can log in over the network until `user-data`
names a user and a key. With a display and a keyboard, Raspberry Pi OS asks for
a user name and a password at the first boot when `user-data` names no user.

`README.txt` beside those two files ends with how to use the entity, when
`pi5-image/template-notes/<kind>.txt` exists. `am824-to-aaf-48k`, the 48 kHz
bridge from AM824 to AAF, has one.

Never hand on an image built with `--user` or `--wifi-ssid`: the first lets its
key's owner log in, and the second holds the network's key.

### With another name

The card calls itself `statusbar-<kind>-<N>` (`statusbar-aaf-bridge-<N>` for
either bridge, `statusbar-<N>` with no entity), N from its MAC address.
`--hostname-prefix` gives another prefix:

    ./scripts/build-pi5-image.sh --entity audio-tones-aaf --hostname-prefix studio-tones

### From packages already built

The first line above builds everything: the statusbar packages, linuxptp4avb
with its linuxptp variant, and the kernel. To take the statusbar packages
from a directory, such as the `.deb` files of a CI run (statusbar-core,
-crypto, -audio, -avb, -avb-wireshark and -atdecc-control):

    ./scripts/build-pi5-image.sh --debs /path/to/debs --entity audio-tones-aaf

That still builds linuxptp4avb, and the kernel when
`rtkernel/variants/<variant>/out/` has none. To build nothing at all, when an
earlier run left the gPTP packages in `deb-output/` and the kernel in its
`out/`:

    ./scripts/build-pi5-image.sh --skip-build --debs /path/to/debs --entity audio-tones-aaf
    ./scripts/build-pi5-image.sh --skip-build --entity audio-tones-aaf      # statusbar packages from deb-output/ too

With nothing to build, an image takes about two minutes on an Apple silicon
Mac.

### Other sizes, kernels and places

    ./scripts/build-pi5-image.sh --grow 8G                     # 8 GB of free space on the root filesystem, not 2
    ./scripts/build-pi5-image.sh --kernel <variant>            # another entry of rtkernel/variants/
    ./scripts/build-pi5-image.sh --output /path/to/images      # not image-output/

### Then

    pi5-image/boot-test.sh image-output/statusbar-pi5-<version>-<UTC time>.img.xz
    xzcat image-output/statusbar-pi5-<version>-<UTC time>.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress

The two sections below say what the test checks and how else to write a card.

## Test an image before writing it

    pi5-image/boot-test.sh image-output/statusbar-pi5-<version>-<UTC time>.img.xz

boots the image's root filesystem in systemd-nspawn, on a scratch copy, and
checks its first boot: the system comes up with no ordering cycle, cloud-init
finishes, eth0 takes IPv4 and IPv6 link-local addresses, the web control
surface answers over both from the far end of the link, avahi runs, no account
has a password that nobody chose, every user of `user-data` is there, and a
Wi-Fi network that `network-config` names is there with Wi-Fi enabled. A
container has no radio, so joining the network is first tried on the card
itself. `USER_DATA=<file>` and `NETWORK_CONFIG=<file>` boot the image with
those files in place of its own, to try what someone fills in. It prints PASS or FAIL for each and exits 1 if any failed. Reading the image's
files catches less: an ordering cycle that drops cloud-init, or a
NetworkManager setting lost at first boot, shows only in a real boot.

gptp and the AVB node are masked during the test, since there is no network
card clock or AVB network in a container (`NOMASK=1` leaves them on). A few
units always fail in a container (the EEPROM check, the swap file, growing the
root filesystem, and `chrony-wait.service`, since chrony cannot set the clock
there) and are reported, not counted. chrony-wait holds the boot for its three
minutes first, so a run takes about five.

It needs an arm64 container host, so that the image's programs run natively:
the podman machine's root connection on an Apple silicon Mac, or arm64 Linux,
where it runs podman through sudo as the image script does.

## Write a card

With Raspberry Pi Imager: choose "Use custom" and pick the `.img.xz`. Imager
offers no settings (user, Wi-Fi) for a custom image, so an image meant to be
logged into is built with `--user` and `--ssh-key` (or `--password`), and one
that joins a Wi-Fi network with `--wifi-ssid`: the user goes into cloud-init's
`user-data` on the boot partition and is made at first boot. Without them the image holds no user, password or key, and SSH is off.
`user-data` and `network-config` on the boot partition can also be edited by
hand before the first boot.

Or with `dd` (check the device name first):

    xzcat statusbar-pi5-....img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress

The root filesystem grows to fill the card at first boot.

## Not in the image

Anything that belongs to one site: NTP servers (chrony uses the Debian pool
until configured), tunnels, and saved entity state. Configure those per node.

## Change the base image

Update the three lines of `base.conf` together: the URL, its published sha256,
and the name. The script refuses a download whose sha256 does not match.
