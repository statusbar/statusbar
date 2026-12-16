#!/usr/bin/env bash
# Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com>
# SPDX-License-Identifier: MIT
#
# Boot a finished Raspberry Pi 5 image in systemd-nspawn and check its first
# boot, before anyone writes it to a card. Reading the image's files is not
# enough: an ordering cycle that drops cloud-init, or a NetworkManager setting
# lost on first boot, shows only when the system really boots.
#
# Usage: pi5-image/boot-test.sh <image.img.xz | image.img>
#
# USER_DATA=<file> and NETWORK_CONFIG=<file> take the place of those files on
# the boot partition of the scratch copy, as someone editing the card would.
#
# The image's root filesystem boots on a scratch copy, so the image file is
# never changed. eth0 is one end of a veth pair with no DHCP server on it, as
# on a cable straight to a computer. gptp and the AVB node are masked, since
# there is no network card clock or AVB network to run them on (NOMASK=1
# leaves them as they are). The checks:
#   - the system comes up (running, or degraded only by units that cannot
#     work in a container), with no ordering cycle;
#   - cloud-init finishes;
#   - eth0 takes IPv4 and IPv6 link-local addresses;
#   - the web control surface answers HTTP 200 over both, from the far end of
#     the link, when the image has it;
#   - where network-config names a Wi-Fi network, NetworkManager has it and its
#     key, Wi-Fi is enabled, and the country is on the kernel command line (a
#     container has no radio to join with);
#   - no account can be logged into with a password nobody chose, and every
#     user that user-data names is there, with its SSH keys;
#   - avahi runs.
# It prints PASS or FAIL for each and exits 1 if any failed.
#
# Needs podman and an arm64 container host, so that nspawn runs the image's
# programs natively, and a podman that runs as root: on an Apple silicon Mac
# the podman machine's root connection (CONTAINER_CONNECTION, default
# podman-machine-default-root); on arm64 Linux, sudo for the podman calls when
# the script is not run as root (root-podman.sh). It reuses
# build-pi5-image.sh's tools container and installs systemd-container,
# iproute2, procps and curl in it on each run, so it needs network access. A
# run takes a few minutes.
set -euo pipefail

TOOLS_IMAGE="localhost/statusbar-pi5-image-tools:trixie"
die() {
    echo "boot-test: $*" >&2
    exit 2
}

# These fail in any container: no EEPROM, no swap file loop, no real disk to
# grow, networkd is not the network manager on the image, and chrony cannot
# set the clock without CAP_SYS_TIME, so chrony-wait times out. userconfig asks
# for a user name on the display, where user-data names none; with no display it
# restarts again and again, and each time systemd tries the swap file's units
# again, until rpi-resize-swap-file reaches its start limit.
EXPECTED_FAILED="chrony-wait.service rpi-eeprom-update.service rpi-resize-swap-file.service rpi-setup-loop@var-swap.service systemd-growfs-root.service systemd-networkd-wait-online.service userconfig.service"

# ---- inside the privileged container ----------------------------------------

inside() {
    # Globals, not locals: the EXIT trap reads them.
    src=$1 img=/var/tmp/boot-test.img root=/mnt/boot-test
    rloop="" bloop="" ns="" leader="" failures=0

    cleanup() {
        if [ -n "$leader" ]; then
            kill -RTMIN+4 "$leader" 2> /dev/null || true
        fi
        if [ -n "$ns" ]; then
            for _ in $(seq 1 20); do
                kill -0 "$ns" 2> /dev/null || break
                sleep 1
            done
            kill -9 "$ns" 2> /dev/null || true
            sleep 2
        fi
        umount "$root/boot/firmware" 2> /dev/null || true
        umount "$root" 2> /dev/null || true
        [ -z "$bloop" ] || losetup -d "$bloop" 2> /dev/null || true
        [ -z "$rloop" ] || losetup -d "$rloop" 2> /dev/null || true
        rm -f "$img"
    }
    trap cleanup EXIT

    pass() { echo "PASS  $*"; }
    fail() {
        echo "FAIL  $*"
        failures=$((failures + 1))
    }

    apt-get -qq update > /dev/null 2>&1
    apt-get -qq install -y systemd-container iproute2 procps curl > /dev/null 2>&1 ||
        die "cannot install systemd-container, iproute2, procps and curl"
    for i in $(seq 0 31); do
        [ -e "/dev/loop$i" ] || mknod "/dev/loop$i" b 7 "$i"
    done

    case "$src" in
        *.xz) xz -dc "$src" > "$img" ;;
        *) cp "$src" "$img" ;;
    esac

    # Partition 1 is the boot partition, 2 the root filesystem.
    local parts boot_start boot_size root_start root_size
    parts=$(sfdisk -d "$img" | sed -n 's/.*start= *\([0-9]*\), *size= *\([0-9]*\).*/\1 \2/p')
    read -r boot_start boot_size < <(echo "$parts" | sed -n 1p)
    read -r root_start root_size < <(echo "$parts" | sed -n 2p)
    [ -n "${root_size:-}" ] || die "no second partition in $src"
    rloop=$(losetup -f --show -o $((root_start * 512)) --sizelimit $((root_size * 512)) "$img")
    bloop=$(losetup -f --show -o $((boot_start * 512)) --sizelimit $((boot_size * 512)) "$img")
    mkdir -p "$root"
    mount "$rloop" "$root"
    mount "$bloop" "$root/boot/firmware"

    [ ! -f /edit/user-data ] || cp /edit/user-data "$root/boot/firmware/user-data"
    [ ! -f /edit/network-config ] || cp /edit/network-config "$root/boot/firmware/network-config"

    # No disk to check and mount: fstab names only /proc.
    printf 'proc /proc proc defaults 0 0\n' > /tmp/boot-test-fstab
    if [ -z "${NOMASK:-}" ]; then
        for u in gptp.service statusbar-avb-node.service; do
            ln -sf /dev/null "$root/etc/systemd/system/$u"
        done
    fi
    local web=0
    [ -e "$root/etc/systemd/system/statusbar-widget-bridge.service" ] && web=1

    systemd-nspawn -q -D "$root" --boot --bind-ro=/tmp/boot-test-fstab:/etc/fstab \
        --network-veth-extra=sbhost:eth0 --machine=pi5boottest --register=no \
        --keep-unit --console=passive > /tmp/boot-test.log 2>&1 &
    ns=$!
    for _ in $(seq 1 60); do
        ip link set sbhost up 2> /dev/null || true
        leader=$(pgrep -x systemd | head -1 || true)
        [ -n "$leader" ] && break
        sleep 1
    done
    [ -n "$leader" ] || {
        tail -20 /tmp/boot-test.log
        die "the image did not boot"
    }
    X() { nsenter -t "$leader" -a -- "$@"; }

    # chrony cannot set the clock without CAP_SYS_TIME, so chrony-wait can hold
    # multi-user.target for its full three minutes here.
    local state=""
    for _ in $(seq 1 150); do
        ip link set sbhost up 2> /dev/null || true
        state=$(X systemctl is-system-running 2> /dev/null || true)
        case "$state" in running | degraded) break ;; esac
        sleep 2
    done

    local failed unexpected=""
    failed=$(X systemctl --failed --no-legend --plain --no-pager 2> /dev/null | awk '{print $1}')
    for u in $failed; do
        case " $EXPECTED_FAILED " in *" $u "*) ;; *) unexpected="$unexpected $u" ;; esac
    done
    case "$state" in
        running) pass "system running" ;;
        degraded)
            if [ -z "$unexpected" ]; then
                pass "system degraded only by units that cannot run in a container:" $failed
            else
                fail "system degraded; failed units:$unexpected"
                for u in $unexpected; do X journalctl -b --no-pager -u "$u" 2> /dev/null | tail -5; done
            fi
            ;;
        *) fail "system state '${state:-none}' after 5 minutes" ;;
    esac

    if X journalctl -b --no-pager 2> /dev/null | grep -q -i -e "ordering cycle"; then
        fail "ordering cycle:"
        X journalctl -b --no-pager | grep -i -A2 "ordering cycle" | head -12
    else
        pass "no ordering cycle"
    fi

    local ci
    ci=$(X cloud-init status 2> /dev/null || true)
    case "$ci" in
        *"status: done"*) pass "cloud-init done" ;;
        *) fail "cloud-init: ${ci:-no status}" ;;
    esac

    local ll4="" ll6=""
    for _ in $(seq 1 30); do
        ll4=$(X ip -4 -br addr show eth0 2> /dev/null | tr ' ' '\n' | grep -m1 '^169\.254\.' | cut -d/ -f1 || true)
        ll6=$(X ip -6 -br addr show eth0 2> /dev/null | tr ' ' '\n' | grep -m1 '^fe80' | cut -d/ -f1 || true)
        [ -n "$ll4" ] && [ -n "$ll6" ] && break
        sleep 2
    done
    if [ -n "$ll4" ] && [ -n "$ll6" ]; then
        pass "eth0 link-local $ll4 and $ll6"
    else
        fail "eth0 link-local addresses: IPv4 '${ll4:-none}', IPv6 '${ll6:-none}'"
    fi

    if [ "$web" = 1 ]; then
        ip addr add 169.254.99.1/16 dev sbhost 2> /dev/null || true
        local code
        if [ -n "$ll4" ]; then
            code=$(curl -s -m 5 -o /dev/null -w '%{http_code}' "http://$ll4/" || true)
            if [ "$code" = 200 ]; then pass "web UI over IPv4"; else fail "web UI over IPv4: HTTP ${code:-none}"; fi
        fi
        if [ -n "$ll6" ]; then
            code=$(curl -g -s -m 5 -o /dev/null -w '%{http_code}' "http://[$ll6%25sbhost]/" || true)
            if [ "$code" = 200 ]; then pass "web UI over IPv6"; else fail "web UI over IPv6: HTTP ${code:-none}"; fi
        fi
    else
        echo "SKIP  web UI (the image was built with --no-web-ui)"
    fi

    if grep -q '^  wifis:' "$root/boot/firmware/network-config"; then
        local wifi key=""
        wifi=$(X nmcli -t -f UUID,TYPE connection show 2> /dev/null | sed -n 's/:802-11-wireless$//p' | head -1 || true)
        [ -z "$wifi" ] || key=$(X nmcli -s -g 802-11-wireless-security.psk connection show "$wifi" 2> /dev/null || true)
        if [ "${#key}" -ge 8 ] && [ "$(X nmcli radio wifi 2> /dev/null || true)" = enabled ] &&
            grep -q ' cfg80211\.ieee80211_regdom=[A-Z][A-Z]' "$root/boot/firmware/cmdline.txt"; then
            pass "Wi-Fi enabled, $(grep -o 'ieee80211_regdom=[A-Z]*' "$root/boot/firmware/cmdline.txt"), network $(X nmcli -e no -g 802-11-wireless.ssid connection show "$wifi")"
        else
            fail "Wi-Fi: connection '${wifi:-none}', key of ${#key} characters, radio $(X nmcli radio wifi 2> /dev/null || echo unknown), $(grep -o 'ieee80211_regdom=[A-Z]*' "$root/boot/firmware/cmdline.txt" || echo no country)"
        fi
    else
        pass "no Wi-Fi network named; Wi-Fi $(X nmcli radio wifi 2> /dev/null || echo unknown)"
    fi

    local user users open keys
    users=$(sed -n 's/^  - name: *//p' "$root/boot/firmware/user-data")
    open=$(X awk -F: '$2 !~ /^[!*]/ { print $1 }' /etc/shadow | tr '\n' ' ')
    if [ -z "$open" ] || grep -q '^    passwd:' "$root/boot/firmware/user-data"; then
        pass "accounts with a password: ${open:-none}"
    else
        fail "accounts with a password that user-data does not give: $open"
    fi
    for user in $users; do
        keys=$(X sh -c "cat ~$user/.ssh/authorized_keys" 2> /dev/null | grep -c '^[a-z]' || true)
        if X id "$user" > /dev/null 2>&1 && X su "$user" -c 'sudo -n true' 2> /dev/null; then
            pass "user $user with sudo, $keys SSH key(s)"
        else
            fail "user $user is not there, or has no sudo"
        fi
    done
    echo "----  ssh $(X systemctl is-active ssh 2> /dev/null || true)"

    if [ "$(X systemctl is-active avahi-daemon 2> /dev/null || true)" = active ]; then
        pass "avahi running"
    else
        fail "avahi not running"
    fi

    echo "----  hostname $(X hostname 2> /dev/null || echo unknown)"
    X dpkg-query -W -f '----  ${Package} ${Version}\n' 'statusbar-*' linuxptp4avb 2> /dev/null || true

    if [ "$failures" -eq 0 ]; then
        echo "boot-test: all checks passed"
        exit 0
    fi
    echo "boot-test: $failures check(s) failed; the boot log tail:"
    tail -10 /tmp/boot-test.log
    exit 1
}

if [ "${1:-}" = "--inside" ]; then
    inside "$2"
fi

# ---- on the host -------------------------------------------------------------

[ $# -eq 1 ] || die "usage: $0 <image.img.xz | image.img>"
[ -f "$1" ] || die "no image $1"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_DIR="$(cd "$(dirname "$1")" && pwd)"
IMAGE_NAME="$(basename "$1")"
command -v podman > /dev/null || die "podman is not installed"

# shellcheck source=pi5-image/root-podman.sh
. "$HERE/root-podman.sh"
root_podman_setup "the boot test"

arch=$(root_podman info --format '{{.Host.Arch}}')
case "$arch" in
    arm64 | aarch64) ;;
    *) die "the container host is $arch; nspawn needs an arm64 host to boot the image" ;;
esac

root_podman build -q -t "$TOOLS_IMAGE" "$HERE" > /dev/null
exec_args=(run --rm --privileged --cgroupns=host
    -v /sys/fs/cgroup:/sys/fs/cgroup:rw
    -v "$HERE:/pi5:ro"
    -v "$IMAGE_DIR:/in:ro")
[ -z "${NOMASK:-}" ] || exec_args+=(-e NOMASK=1)
for edit in "${USER_DATA:+user-data=$USER_DATA}" "${NETWORK_CONFIG:+network-config=$NETWORK_CONFIG}"; do
    [ -n "$edit" ] || continue
    [ -f "${edit#*=}" ] || die "no file ${edit#*=}"
    exec_args+=(-v "$(cd "$(dirname "${edit#*=}")" && pwd)/$(basename "${edit#*=}"):/edit/${edit%%=*}:ro")
done
root_podman "${exec_args[@]}" "$TOOLS_IMAGE" bash /pi5/boot-test.sh --inside "/in/$IMAGE_NAME"
