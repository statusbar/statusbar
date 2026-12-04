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
# runs, or none).
set -euo pipefail

: "${BASE_NAME:?}" "${OUTPUT_NAME:?}" "${GROW:?}" "${KVER:?}" "${CMDLINE_ADD:?}" "${ENTITY:?}"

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
    } > "$WORK/manifest.txt"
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
    xz -T0 -6 -c "$IMG" > "/out/$OUTPUT_NAME.img.xz.partial"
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
restore_identity
tidy
return_resolver
verify
write_manifest
unmount_image
compress
log "done: /out/$OUTPUT_NAME.img.xz"
