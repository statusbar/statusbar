#!/usr/bin/env bash
# Runs inside the privileged tools container started by build-pi5-image.sh:
# turns the pinned Raspberry Pi OS Lite image into the statusbar Pi 5 image.
#
# Mounts (set up by build-pi5-image.sh):
#   /pi5    this directory, read-only (packages.txt)
#   /base   the downloaded base image (.img.xz), read-only
#   /stage  the packages to install and build-info.txt, read-only
#   /out    where the finished image, its sha256 and manifest go
#
# Environment: BASE_NAME, OUTPUT_NAME, GROW, KVER, CMDLINE_ADD (kernel
# arguments appended to the base cmdline.txt), ENTITY (the entity kind the card
# runs, or none), HOSTNAME_PREFIX (the card names itself <prefix>-<N>), WEB_UI
# (1: run the web control surface), and NODE_USER, NODE_PASSWORD, NODE_SSH_KEY
# (a user made at first boot; empty for none), WIFI_SSID and WIFI_COUNTRY (the
# Wi-Fi network the card joins; empty for none), and TEMPLATE (1: an image to
# hand on, set up by files on its boot partition).
#
# stdin: the Wi-Fi network's password, when WIFI_SSID names one.
set -euo pipefail

: "${BASE_NAME:?}" "${OUTPUT_NAME:?}" "${GROW:?}" "${KVER:?}" "${CMDLINE_ADD:?}" "${ENTITY:?}"
: "${HOSTNAME_PREFIX:?}" "${WEB_UI:?}"
NODE_USER="${NODE_USER:-}" NODE_PASSWORD="${NODE_PASSWORD:-}" NODE_SSH_KEY="${NODE_SSH_KEY:-}"
MAC_MODEL="${MAC_MODEL:-0}" TEMPLATE="${TEMPLATE:-0}"
WIFI_SSID="${WIFI_SSID:-}" WIFI_COUNTRY="${WIFI_COUNTRY:-}" WIFI_PASSWORD=""
[ -z "$WIFI_SSID" ] || WIFI_PASSWORD=$(cat)
exec < /dev/null

WORK=/var/tmp/pi5-image
IMG="$WORK/$OUTPUT_NAME.img"
ROOT_MNT="$WORK/root"
ROOT_LOOP=""
BOOT_LOOP=""

log() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

cleanup() {
    set +e
    for m in dev/pts dev proc sys boot/firmware ""; do
        mountpoint -q "$ROOT_MNT/$m" && umount -l "$ROOT_MNT/$m"
    done
    [ -n "$BOOT_LOOP" ] && losetup -d "$BOOT_LOOP" 2>/dev/null
    [ -n "$ROOT_LOOP" ] && losetup -d "$ROOT_LOOP" 2>/dev/null
    # $WORK is not removed here: the container runs with --rm, and a mount that
    # failed to come off must never be walked by rm -rf.
    return 0
}
trap cleanup EXIT

in_root() { chroot "$ROOT_MNT" env DEBIAN_FRONTEND=noninteractive LC_ALL=C "$@"; }

# Partition <n>'s start and size, in 512-byte sectors, from sfdisk's dump.
partition() {
    sfdisk -d "$IMG" | awk -v want="$IMG$1" '
        $1 == want {
            for (i = 2; i <= NF; i++) {
                if ($i ~ /^start=/) { s = $(i + 1); if ($i != "start=") s = substr($i, 7) }
                if ($i ~ /^size=/)  { z = $(i + 1); if ($i != "size=")  z = substr($i, 6) }
            }
            gsub(/,/, "", s); gsub(/,/, "", z); print s, z
        }'
}

# A privileged container sees the host's loop devices but gets only the device
# nodes that existed when it started: make the rest before losetup picks one.
loop_nodes() {
    local i
    for i in $(seq 0 31); do
        [ -e "/dev/loop$i" ] || mknod "/dev/loop$i" b 7 "$i"
    done
}

attach() {  # attach <partition number>: a loop device over that partition
    local start size
    read -r start size < <(partition "$1")
    [ -n "$start" ] && [ -n "$size" ] || die "no partition $1 in the image"
    losetup -f --show -o $((start * 512)) --sizelimit $((size * 512)) "$IMG"
}

unpack_and_grow() {
    log "unpacking $BASE_NAME"
    mkdir -p "$WORK"
    xz -dc "/base/$BASE_NAME.img.xz" > "$IMG"
    log "adding $GROW to the root partition"
    truncate -s "+$GROW" "$IMG"
    loop_nodes
    echo ", +" | sfdisk -q --no-reread --no-tell-kernel -N 2 "$IMG"
    ROOT_LOOP=$(attach 2)
    e2fsck -fy "$ROOT_LOOP" > /dev/null || [ $? -le 1 ]
    resize2fs -p "$ROOT_LOOP" > /dev/null
    BOOT_LOOP=$(attach 1)
}

mount_image() {
    mkdir -p "$ROOT_MNT"
    mount "$ROOT_LOOP" "$ROOT_MNT"
    mount "$BOOT_LOOP" "$ROOT_MNT/boot/firmware"
    mount --bind /dev "$ROOT_MNT/dev"
    mount -t devpts devpts "$ROOT_MNT/dev/pts"
    mount -t proc proc "$ROOT_MNT/proc"
    mount -t sysfs sysfs "$ROOT_MNT/sys"
}

# The image keeps its own resolv.conf (a symlink on Raspberry Pi OS); the chroot
# borrows the container's for apt while it runs.
borrow_resolver() {
    if [ -e "$ROOT_MNT/etc/resolv.conf" ] || [ -L "$ROOT_MNT/etc/resolv.conf" ]; then
        mv "$ROOT_MNT/etc/resolv.conf" "$ROOT_MNT/etc/resolv.conf.pi5-image"
    fi
    cp /etc/resolv.conf "$ROOT_MNT/etc/resolv.conf"
}

return_resolver() {
    rm -f "$ROOT_MNT/etc/resolv.conf"
    if [ -e "$ROOT_MNT/etc/resolv.conf.pi5-image" ] || [ -L "$ROOT_MNT/etc/resolv.conf.pi5-image" ]; then
        mv "$ROOT_MNT/etc/resolv.conf.pi5-image" "$ROOT_MNT/etc/resolv.conf"
    fi
}

# Nothing installed may start a service inside the chroot.
hold_services() {
    printf '#!/bin/sh\nexit 101\n' > "$ROOT_MNT/usr/sbin/policy-rc.d"
    chmod 755 "$ROOT_MNT/usr/sbin/policy-rc.d"
}

# What the base image ships that installing packages must not change: its SSH
# host keys (none, generated at first boot) and its machine-id.
note_identity() {
    ls "$ROOT_MNT"/etc/ssh/ssh_host_* 2>/dev/null | sort > "$WORK/host-keys.before" || true
    cp -a "$ROOT_MNT/etc/machine-id" "$WORK/machine-id.before" 2>/dev/null || true
}

restore_identity() {
    ls "$ROOT_MNT"/etc/ssh/ssh_host_* 2>/dev/null | sort > "$WORK/host-keys.after" || true
    comm -13 "$WORK/host-keys.before" "$WORK/host-keys.after" | xargs -r rm -f
    if [ -e "$WORK/machine-id.before" ]; then
        cp -a "$WORK/machine-id.before" "$ROOT_MNT/etc/machine-id"
    fi
}

stage_packages() {
    mkdir -p "$ROOT_MNT/tmp/pi5-debs"
    cp /stage/*.deb "$ROOT_MNT/tmp/pi5-debs/"
}

# The kernel package installs into /boot; the Pi 5 bootloader reads only the FAT
# partition. As rtkernel/deploy.sh does on a running Pi: copy the kernel, its
# initrd, the Pi 5 device trees and the overlays there (plant_boot_files), and
# point config.txt at them.
install_kernel() {
    log "installing kernel $KVER"
    local deb
    deb=$(cd "$ROOT_MNT" && ls "tmp/pi5-debs/linux-image-${KVER}_"*.deb)  # the glob is the image's, not the container's
    in_root apt-get install -y --no-install-recommends "/$deb"
    [ -f "$ROOT_MNT/boot/vmlinuz-$KVER" ] || die "/boot/vmlinuz-$KVER missing after install"
    [ -f "$ROOT_MNT/boot/initrd.img-$KVER" ] || die "/boot/initrd.img-$KVER missing after install"
    cat >> "$ROOT_MNT/boot/firmware/config.txt" <<EOF
# >>> statusbar-rtkernel >>>
[all]
kernel=vmlinuz-$KVER
initramfs initrd.img-$KVER followkernel
# <<< statusbar-rtkernel <<<
EOF
}

# The realtime kernel's own boot files onto the FAT partition, through the hook
# below. It runs after every package is installed: installing packages can
# bring in a newer Raspberry Pi kernel, whose z50-raspi-firmware hook copies
# that kernel's device trees and overlays over these, and the realtime kernel
# booted on another kernel's device tree (a 6.18 tree under 6.12 measured an
# 8.5 us link delay to its gPTP neighbour, which then never synchronised).
plant_boot_files() {
    log "planting the boot files of $KVER"
    install_rtkernel_hook
    in_root /etc/kernel/postinst.d/zz-statusbar-rtkernel "$KVER"
}

# The same copy as a kernel hook on the card, ordered after z50-raspi-firmware,
# so a later apt upgrade that installs a Raspberry Pi kernel or regenerates an
# initrd puts the realtime kernel's files back.
install_rtkernel_hook() {
    local d
    for d in etc/kernel/postinst.d etc/initramfs/post-update.d; do
        mkdir -p "$ROOT_MNT/$d"
        sed "s/@KVER@/$KVER/" /pi5/zz-statusbar-rtkernel > "$ROOT_MNT/$d/zz-statusbar-rtkernel"
        chmod 0755 "$ROOT_MNT/$d/zz-statusbar-rtkernel"
    done
}

# Append only: the base cmdline.txt carries first-boot arguments that stay.
extend_cmdline() {
    local f="$ROOT_MNT/boot/firmware/cmdline.txt" line arg
    line=$(tr -d '\n' < "$f")
    for arg in $CMDLINE_ADD; do
        case " $line " in *" $arg "*) ;; *) line="$line $arg" ;; esac
    done
    printf '%s\n' "$line" > "$f"
}

install_packages() {
    local extra
    extra=$(grep -vE '^[[:space:]]*(#|$)' /pi5/packages.txt | tr '\n' ' ')
    log "installing the statusbar packages, linuxptp4avb and: $extra"
    # shellcheck disable=SC2086
    in_root apt-get install -y --no-install-recommends \
        $(cd "$ROOT_MNT" && ls tmp/pi5-debs/*.deb | grep -v '/linux-image-' | sed 's|^|/|') $extra
}

# gptp, and the entity through the package's own selector: it writes node.conf,
# enables statusbar-avb-node.service (systemd is not running in the chroot, so
# nothing starts) and refuses a kind entities.list does not list.
enable_services() {
    log "enabling gptp and selecting entity $ENTITY"
    in_root systemctl enable gptp.service
    in_root statusbar-avb-entity set "$ENTITY"
}

# How the card names itself, its network, the web control surface and, when
# the build was given one, a user who can log in.
configure_node() {
    log "naming ($HOSTNAME_PREFIX-<eth0 MAC>), network, web control surface"
    sed "s/@PREFIX@/$HOSTNAME_PREFIX/" /pi5/statusbar-hostname > "$ROOT_MNT/usr/local/sbin/statusbar-hostname"
    chmod 0755 "$ROOT_MNT/usr/local/sbin/statusbar-hostname"
    install -m 0644 /pi5/statusbar-hostname.service "$ROOT_MNT/etc/systemd/system/"
    in_root systemctl enable statusbar-hostname.service
    install -m 0644 /pi5/network-config "$ROOT_MNT/boot/firmware/network-config"
    if [ -n "$WIFI_SSID" ]; then add_wifi; fi
    # The IPv4 link-local fallback and the DHCP timeout, as eth0 defaults: see the file.
    install -m 0644 /pi5/statusbar-eth0.nm.conf "$ROOT_MNT/etc/NetworkManager/conf.d/50-statusbar-eth0.conf"
    # NetworkManager-wait-online times out where eth0 has only link-local
    # addresses, which is no failure here: see the file.
    mkdir -p "$ROOT_MNT/etc/systemd/system/NetworkManager-wait-online.service.d"
    install -m 0644 /pi5/statusbar-wait-online.conf "$ROOT_MNT/etc/systemd/system/NetworkManager-wait-online.service.d/50-statusbar.conf"
    # The console login screen names the card and its addresses (agetty fills
    # in \n and \4/\6), so a display shows them without logging in.
    mkdir -p "$ROOT_MNT/etc/issue.d"
    install -m 0644 /pi5/statusbar.issue "$ROOT_MNT/etc/issue.d/statusbar.issue"
    if [ "$WEB_UI" = 1 ]; then
        install -m 0644 /pi5/statusbar-widget-bridge.service "$ROOT_MNT/etc/systemd/system/"
        in_root systemctl enable statusbar-widget-bridge.service
        install -m 0644 /pi5/statusbar-web.avahi.service "$ROOT_MNT/etc/avahi/services/statusbar-web.service"
    fi
    [ "$MAC_MODEL" = 0 ] || select_mac_model
    add_user
    if [ "$TEMPLATE" = 1 ]; then add_template; fi
}

turn_ssh_on() {
    in_root systemctl enable ssh.service
    install -m 0644 /pi5/ssh.avahi.service "$ROOT_MNT/etc/avahi/services/ssh.service"
}

# What the next person fills in, on the boot partition. SSH is on and takes keys
# only, so nobody gets in until they name a user and a key there.
add_template() {
    log "template: user-data and README.txt to fill in, SSH on"
    install -m 0644 /pi5/template-user-data "$ROOT_MNT/boot/firmware/user-data"
    install -m 0644 /pi5/template-README.txt "$ROOT_MNT/boot/firmware/README.txt"
    # How to use this entity, where there is something to say.
    if [ -f "/pi5/template-notes/$ENTITY.txt" ]; then
        cat "/pi5/template-notes/$ENTITY.txt" >> "$ROOT_MNT/boot/firmware/README.txt"
    fi
    turn_ssh_on
}

# The key WPA makes from the password and the network's name, as 64 hex digits,
# so the password itself is not on the card. A password of 64 hex digits is the
# key already.
wifi_key() {
    printf '%s' "$WIFI_PASSWORD" | in_root python3 -c '
import hashlib, os, re, sys
password = sys.stdin.buffer.read()
if re.fullmatch(rb"[0-9A-Fa-f]{64}", password):
    print(password.decode().lower())
else:
    print(hashlib.pbkdf2_hmac("sha1", password, os.fsencode(sys.argv[1]), 4096, 32).hex())
' "$WIFI_SSID"
}

# Raspberry Pi OS keeps the radio off until a country is set. Its netplan sets
# the one that regulatory-domain names, at the first boot: it runs raspi-config,
# which puts the country on the kernel command line and turns Wi-Fi on for good.
add_wifi() {
    log "Wi-Fi network $WIFI_SSID, country $WIFI_COUNTRY"
    local fw="$ROOT_MNT/boot/firmware" key ssid
    grep -q "^${WIFI_COUNTRY}[[:space:]]" "$ROOT_MNT/usr/share/zoneinfo/iso3166.tab" || die "$WIFI_COUNTRY is not a country code"
    key=$(wifi_key)
    ssid=$(printf '%s' "$WIFI_SSID" | sed 's/[\\"]/\\&/g')
    cat >> "$fw/network-config" <<EOF
  wifis:
    wlan0:
      renderer: NetworkManager
      dhcp4: true
      dhcp6: true
      optional: true
      regulatory-domain: "$WIFI_COUNTRY"
      access-points:
        "$ssid":
          password: "$key"
EOF
}

# The bridge's Mac-compatible model and its own model ID, as the comments in its
# configuration file describe: the two settings uncommented.
BRIDGE_TOML=/etc/statusbar-avb/am824-aaf-bridge.toml
MAC_BLOB=/usr/local/share/statusbar-avb/entity_am824_aaf_bridge_mac.bin
MAC_MODEL_ID=70:b3:d5:ff:fe:ed:c0:05
select_mac_model() {
    log "the bridge's Mac-compatible model"
    local f="$ROOT_MNT$BRIDGE_TOML"
    [ -f "$ROOT_MNT$MAC_BLOB" ] || die "$MAC_BLOB is not in the statusbar-avb package"
    sed -i -e "s|^# descriptor-storage = \"$MAC_BLOB\"|descriptor-storage = \"$MAC_BLOB\"|" \
        -e 's|^# \[entity\]$|[entity]|' \
        -e "s|^# model_id = \"$MAC_MODEL_ID\"|model_id = \"$MAC_MODEL_ID\"|" "$f"
}

# The user goes in cloud-init's user-data on the boot partition, where Raspberry
# Pi Imager would put it, and is made at first boot. Only groups the image has.
add_user() {
    [ -n "$NODE_USER" ] || return 0
    log "user $NODE_USER (cloud-init user-data), SSH on"
    local hash="" groups="" g key
    if [ -n "$NODE_PASSWORD" ]; then
        hash=$(printf '%s' "$NODE_PASSWORD" | in_root openssl passwd -6 -stdin)
    fi
    for g in adm dialout cdrom sudo audio video plugdev games users input render netdev spi i2c gpio; do
        grep -q "^$g:" "$ROOT_MNT/etc/group" && groups="$groups${groups:+, }$g"
    done
    {
        echo "#cloud-config"
        echo "# Written by build-pi5-image.sh: the user made at first boot."
        echo "users:"
        echo "  - name: $NODE_USER"
        echo "    groups: [$groups]"
        echo "    shell: /bin/bash"
        echo '    sudo: "ALL=(ALL) NOPASSWD:ALL"'
        if [ -n "$hash" ]; then
            echo "    lock_passwd: false"
            echo "    passwd: \"$hash\""
        else
            echo "    lock_passwd: true"
        fi
        if [ -n "$NODE_SSH_KEY" ]; then
            echo "    ssh_authorized_keys:"
            printf '%s\n' "$NODE_SSH_KEY" | while IFS= read -r key; do
                [ -n "$key" ] && echo "      - \"$key\""
            done
        fi
        if [ -n "$hash" ]; then echo "ssh_pwauth: true"; else echo "ssh_pwauth: false"; fi
    } > "$ROOT_MNT/boot/firmware/user-data"
    turn_ssh_on
}

tidy() {
    rm -f "$ROOT_MNT/usr/sbin/policy-rc.d"
    rm -rf "$ROOT_MNT/tmp/pi5-debs"
    in_root apt-get clean
    rm -rf "$ROOT_MNT"/var/lib/apt/lists/*
}

# Every staged package is installed at its own version, both services are
# enabled, and the boot partition holds what config.txt and cmdline.txt name.
verify() {
    log "checking the image"
    local deb pkg want have fw="$ROOT_MNT/boot/firmware" arg
    for deb in /stage/*.deb; do
        pkg=$(dpkg-deb -f "$deb" Package)
        want=$(dpkg-deb -f "$deb" Version)
        have=$(in_root dpkg-query -W -f '${Version}' "$pkg" 2>/dev/null || true)
        [ "$have" = "$want" ] || die "$pkg is ${have:-not installed}, expected $want"
    done
    [ "$(in_root systemctl is-enabled gptp.service)" = enabled ] || die "gptp.service is not enabled"
    [ "$(in_root statusbar-avb-entity show)" = "$ENTITY" ] || die "node.conf does not select $ENTITY"
    local node want_node=enabled
    [ "$ENTITY" = none ] && want_node=disabled
    node=$(in_root systemctl is-enabled statusbar-avb-node.service || true)
    [ "$node" = "$want_node" ] || die "statusbar-avb-node.service is $node, expected $want_node"
    for unit in statusbar-avb-entity.service statusbar-avb-tone-generator.service; do
        [ "$(in_root systemctl is-enabled "$unit" || true)" = disabled ] || die "$unit is enabled beside the node service"
    done
    [ -f "$fw/vmlinuz-$KVER" ] && [ -f "$fw/initrd.img-$KVER" ] || die "kernel or initrd missing from the boot partition"
    verify_boot_files "$fw"
    grep -qx "kernel=vmlinuz-$KVER" "$fw/config.txt" || die "config.txt does not boot vmlinuz-$KVER"
    for arg in $CMDLINE_ADD; do
        grep -q -- " $arg\b" "$fw/cmdline.txt" || die "cmdline.txt lacks $arg"
    done
    [ ! -e "$ROOT_MNT/usr/sbin/policy-rc.d" ] || die "policy-rc.d left in the image"
    verify_node
}

# What configure_node set up is there and enabled.
verify_node() {
    local fw="$ROOT_MNT/boot/firmware"
    grep -qx "PREFIX=$HOSTNAME_PREFIX" "$ROOT_MNT/usr/local/sbin/statusbar-hostname" || die "statusbar-hostname does not name $HOSTNAME_PREFIX-<N>"
    [ "$(in_root systemctl is-enabled statusbar-hostname.service)" = enabled ] || die "statusbar-hostname.service is not enabled"
    # It runs before cloud-init-local.service, so it must be an early-boot unit.
    grep -qx 'DefaultDependencies=no' "$ROOT_MNT/etc/systemd/system/statusbar-hostname.service" || die "statusbar-hostname.service would make an ordering cycle with cloud-init"
    [ -L "$ROOT_MNT/etc/systemd/system/sysinit.target.wants/statusbar-hostname.service" ] || die "statusbar-hostname.service is not wanted by sysinit.target"
    if [ -n "$WIFI_SSID" ]; then
        verify_wifi
    else
        cmp -s /pi5/network-config "$fw/network-config" || die "network-config on the boot partition is not the image's"
    fi
    cmp -s /pi5/statusbar-eth0.nm.conf "$ROOT_MNT/etc/NetworkManager/conf.d/50-statusbar-eth0.conf" || die "NetworkManager has no eth0 link-local fallback"
    cmp -s /pi5/statusbar-wait-online.conf "$ROOT_MNT/etc/systemd/system/NetworkManager-wait-online.service.d/50-statusbar.conf" || die "NetworkManager-wait-online would fail on a network without DHCP"
    cmp -s /pi5/statusbar.issue "$ROOT_MNT/etc/issue.d/statusbar.issue" || die "the console login screen does not name the card"
    if [ "$WEB_UI" = 1 ]; then
        [ "$(in_root systemctl is-enabled statusbar-widget-bridge.service)" = enabled ] || die "statusbar-widget-bridge.service is not enabled"
        [ -x "$ROOT_MNT/usr/local/bin/statusbar-widget-bridge" ] || die "statusbar-widget-bridge is not installed"
    fi
    if [ "$MAC_MODEL" = 1 ]; then
        grep -qx "descriptor-storage = \"$MAC_BLOB\"" "$ROOT_MNT$BRIDGE_TOML" || die "$BRIDGE_TOML does not select the Mac-compatible model"
        grep -qx "model_id = \"$MAC_MODEL_ID\"" "$ROOT_MNT$BRIDGE_TOML" || die "$BRIDGE_TOML does not set the Mac-compatible model ID"
        grep -qx '\[entity\]' "$ROOT_MNT$BRIDGE_TOML" || die "$BRIDGE_TOML has no [entity] table"
    fi
    if [ "$TEMPLATE" = 1 ]; then verify_template; fi
    if [ -n "$NODE_USER" ]; then
        grep -q "^  - name: $NODE_USER\$" "$fw/user-data" || die "user-data does not make $NODE_USER"
        [ "$(in_root systemctl is-enabled ssh.service)" = enabled ] || die "ssh.service is not enabled"
    fi
}

# A template holds nobody's login, key, host key or network.
verify_template() {
    local fw="$ROOT_MNT/boot/firmware"
    cmp -s /pi5/template-user-data "$fw/user-data" || die "user-data on the boot partition is not the template's"
    [ "$(in_root systemctl is-enabled ssh.service)" = enabled ] || die "ssh.service is not enabled"
    ! ls "$ROOT_MNT"/etc/ssh/ssh_host_*_key > /dev/null 2>&1 || die "an SSH host key is in the image"
    [ -z "$(find "$ROOT_MNT/home" "$ROOT_MNT/root" -name authorized_keys)" ] || die "an authorized SSH key is in the image"
    [ -z "$(in_root awk -F: '$2 !~ /^[!*]/ { print $1 }' /etc/shadow)" ] || die "an account in the image has a password"
}

# network-config still reads as the image's with the one network added, and
# netplan takes it. It is tried without the country, which would have netplan
# unblock the radio of the computer that builds the image.
verify_wifi() {
    local fw="$ROOT_MNT/boot/firmware" try
    in_root python3 -c '
import os, sys, yaml
wlan0 = yaml.safe_load(open("/boot/firmware/network-config", encoding="utf-8"))["network"]["wifis"]["wlan0"]
names = [os.fsencode(name) for name in wlan0["access-points"]]
sys.exit(names != [os.fsencode(sys.argv[1])] or wlan0["regulatory-domain"] != sys.argv[2])
' "$WIFI_SSID" "$WIFI_COUNTRY" || die "network-config does not name the Wi-Fi network $WIFI_SSID and the country $WIFI_COUNTRY"
    head -c "$(stat -c %s /pi5/network-config)" "$fw/network-config" | cmp -s - /pi5/network-config || die "network-config lost its eth0 part"
    try=$(in_root mktemp -d)
    in_root install -D -m 0600 /boot/firmware/network-config "$try/etc/netplan/50-cloud-init.yaml"
    sed -i '/^ *regulatory-domain:/d' "$ROOT_MNT$try/etc/netplan/50-cloud-init.yaml"
    in_root netplan generate --root-dir "$try" || die "netplan refuses network-config"
    ls "$ROOT_MNT$try"/run/NetworkManager/system-connections/netplan-wlan0-*.nmconnection > /dev/null 2>&1 || die "netplan makes no Wi-Fi connection"
    rm -rf "${ROOT_MNT:?}$try"
}

# The boot partition's kernel, initrd, device trees and overlays are the
# realtime kernel's, byte for byte.
verify_boot_files() {
    local fw="$1" lib="$ROOT_MNT/usr/lib/linux-image-$KVER" dir f
    cmp -s "$ROOT_MNT/boot/vmlinuz-$KVER" "$fw/vmlinuz-$KVER" || die "vmlinuz-$KVER on the boot partition is not the kernel's"
    cmp -s "$ROOT_MNT/boot/initrd.img-$KVER" "$fw/initrd.img-$KVER" || die "initrd.img-$KVER on the boot partition is not the kernel's"
    dir=$(dirname "$(find "$lib" -name 'bcm2712-rpi-5-b.dtb' -print -quit)")
    for f in "$dir"/bcm2712-*.dtb; do
        cmp -s "$f" "$fw/$(basename "$f")" || die "$(basename "$f") on the boot partition is not $KVER's"
    done
    dir=$(find "$lib" -type d -name overlays -print -quit)
    [ -z "$dir" ] || for f in "$dir"/*.dtbo; do
        cmp -s "$f" "$fw/overlays/$(basename "$f")" || die "overlay $(basename "$f") is not $KVER's"
    done
}

write_manifest() {
    {
        echo "image:  $OUTPUT_NAME"
        echo "built:  $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "base:   $BASE_NAME"
        echo "kernel: $KVER"
        echo "cmdline: $(cat "$ROOT_MNT/boot/firmware/cmdline.txt")"
        echo
        cat /stage/build-info.txt
        echo
        echo "packages:"
        in_root dpkg-query -W -f '  ${Package} ${Version}\n' \
            'statusbar-*' linuxptp4avb linuxptp "linux-image-$KVER" \
            $(grep -vE '^[[:space:]]*(#|$)' /pi5/packages.txt)
        echo
        echo "entity: $ENTITY (statusbar-avb-node.service; change with statusbar-avb-entity set <kind>)"
        echo "hostname: $HOSTNAME_PREFIX-<low 3 bytes of eth0's MAC, decimal> at first boot; the entity name follows it"
        echo "network: eth0 DHCPv4 with IPv4 link-local fallback, DHCPv6/SLAAC, IPv6 link-local; mDNS (avahi)"
        if [ -n "$WIFI_SSID" ]; then
            echo "wifi: joins $WIFI_SSID, country $WIFI_COUNTRY; its key is on the boot partition, so keep this image private"
        else
            echo "wifi: off until network-config on the boot partition names a country and a network"
        fi
        if [ "$WEB_UI" = 1 ]; then echo "web ui: statusbar-widget-bridge, ATDECC on eth0, http port 80 on every interface"; else echo "web ui: none"; fi
        if [ "$MAC_MODEL" = 1 ]; then echo "model: the bridge's Mac-compatible model ($MAC_BLOB, model ID $MAC_MODEL_ID)"; fi
        if [ "$TEMPLATE" = 1 ]; then echo "template: user-data and network-config on the boot partition are to be filled in; SSH on, keys only"; fi
        echo "user: ${NODE_USER:-none}${NODE_USER:+ (SSH on${NODE_SSH_KEY:+, key}${NODE_PASSWORD:+, password})}"
    } > "$WORK/manifest.txt"
}

# A deleted file's contents stay in the free blocks: the packages, and the
# borrowed resolv.conf with the name of the builder's own network. Empty them,
# so the image holds only what is in its files.
empty_free_space() {
    log "emptying the free space"
    sync
    fstrim "$ROOT_MNT" 2> /dev/null && return 0
    dd if=/dev/zero of="$ROOT_MNT/zero-fill" bs=4M 2> /dev/null || true  # ends when the partition is full
    sync
    rm -f "$ROOT_MNT/zero-fill"
}

unmount_image() {
    local m
    for m in dev/pts dev proc sys boot/firmware ""; do
        umount "$ROOT_MNT/$m"
    done
    e2fsck -fy "$ROOT_LOOP" > /dev/null || [ $? -le 1 ]
    losetup -d "$BOOT_LOOP" "$ROOT_LOOP"
    BOOT_LOOP=""
    ROOT_LOOP=""
}

compress() {
    log "compressing $OUTPUT_NAME.img.xz"
    # With a network's key in it, the image is its owner's alone to read.
    (
        [ -z "$WIFI_SSID" ] || umask 077
        xz -T0 -6 -c "$IMG" > "/out/$OUTPUT_NAME.img.xz.partial"
    )
    mv "/out/$OUTPUT_NAME.img.xz.partial" "/out/$OUTPUT_NAME.img.xz"
    cp "$WORK/manifest.txt" "/out/$OUTPUT_NAME.manifest.txt"
    (cd /out && sha256sum "$OUTPUT_NAME.img.xz" > "$OUTPUT_NAME.img.xz.sha256")
}

unpack_and_grow
mount_image
borrow_resolver
hold_services
note_identity
in_root apt-get update -qq
stage_packages
install_kernel
extend_cmdline
install_packages
plant_boot_files
enable_services
configure_node
restore_identity
tidy
return_resolver
verify
write_manifest
empty_free_space
unmount_image
compress
log "done: /out/$OUTPUT_NAME.img.xz"
