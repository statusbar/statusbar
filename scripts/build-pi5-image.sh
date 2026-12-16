#!/usr/bin/env bash
# Build a Raspberry Pi 5 SD-card image: the statusbar packages, the realtime
# kernel and linuxptp4avb, installed into a pinned Raspberry Pi OS Lite image
# (arm64, Debian trixie). gptp and the selected AVB entity start at first boot.
# The .img.xz in image-output/ is written to a card with Raspberry Pi Imager
# ("Use custom") or xzcat | dd. See pi5-image/README.md.
#
# Usage: ./scripts/build-pi5-image.sh [options]
#   --kernel <variant>  rtkernel variant (default 6.12.90-nohzfull-rt+)
#   --entity <kind>     the AVB entity the card runs (default tone-generator;
#                       none for no entity); on the card,
#                       `statusbar-avb-entity list` and `set <kind>` change it
#   --debs <dir>        take the statusbar packages from <dir>, e.g. the .debs
#                       of a CI run, instead of building them
#   --skip-build        build nothing: use deb-output/ and the kernel already in
#                       rtkernel/variants/<variant>/out/
#   --hostname-prefix <p>  the card names itself <p>-<N> at first boot, N the
#                       low three bytes of eth0's MAC as a decimal number; the
#                       AVB entity takes the hostname as its name (default
#                       statusbar-aaf-bridge for the two bridges,
#                       statusbar-<kind> for another kind, statusbar for none)
#   --user <name>       a user made at first boot (cloud-init user-data), with
#                       sudo; SSH is turned on. Raspberry Pi Imager offers no
#                       settings for a custom image, so this is how to log in
#   --ssh-key <file>    public key(s) the user logs in with (with --user)
#   --password <pw>     the user's password, stored hashed; password logins over
#                       SSH are allowed only when one is given (with --user)
#   --wifi-ssid <name>  join this Wi-Fi network from the first boot. AVB and the
#                       web control surface's ATDECC side stay on eth0; its
#                       pages and SSH answer over Wi-Fi too
#   --wifi-country <CC> the two-letter country the radio is used in, such as US
#                       (with --wifi-ssid, which needs it)
#   --wifi-password-file <file>  the network's password, the file's first line
#                       (with --wifi-ssid); without it the script asks. The
#                       image holds the key made from it: keep it private
#   --template          an image to hand to someone else: no user, key or Wi-Fi
#                       network in it, SSH on (keys only), and files on the boot
#                       partition to fill in before the first boot
#   --mac-model         with --entity am824-aaf-bridge: select the bridge's
#                       Mac-compatible model (a static audio map on the AM824
#                       input, so a Mac can send it audio; not strictly Milan)
#   --no-web-ui         leave out the web control surface (statusbar-widget-bridge,
#                       an ATDECC controller on eth0, port 80)
#   --grow <size>       space added to the root filesystem (default 2G)
#   --output <dir>      where the image goes (default image-output/)
#   -h, --help          this text
#
# Needs podman. Packages build in containers as usual. The image itself is
# assembled in a privileged container, since it loop-mounts the image's
# partitions, and that container needs a podman that runs as root: on a Mac
# the podman machine's root connection (CONTAINER_CONNECTION, default
# podman-machine-default-root), so the machine itself can stay rootless; on
# Linux, sudo for that one step when the script is not run as root. Which it
# is, and whether it works, is settled before anything is built
# (pi5-image/root-podman.sh).
# The container and the image's chroot are arm64: native on an arm64 host,
# through qemu-user binfmt elsewhere.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HERE="$ROOT/pi5-image"
KERNEL_VARIANT="6.12.90-nohzfull-rt+"
ENTITY="tone-generator"
DEBS_DIR=""
SKIP_BUILD=0
GROW="2G"
HOSTNAME_PREFIX=""
NODE_USER=""
NODE_PASSWORD=""
NODE_SSH_KEY_FILE=""
WIFI_SSID=""
WIFI_COUNTRY=""
WIFI_PASSWORD_FILE=""
WIFI_PASSWORD=""
TEMPLATE=0
WEB_UI=1
MAC_MODEL=0
OUTPUT="$ROOT/image-output"
CACHE="$ROOT/.cache/pi5-image"
TOOLS_IMAGE="localhost/statusbar-pi5-image-tools:trixie"
# The runtime packages. The -dev packages stay out of the image.
STATUSBAR_PACKAGES="statusbar-core statusbar-crypto statusbar-audio statusbar-avb statusbar-avb-wireshark statusbar-atdecc-control"

usage() { sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'; }
log() { printf '\n=== %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --kernel) KERNEL_VARIANT="${2:?--kernel needs a variant}"; shift 2 ;;
        --entity) ENTITY="${2:?--entity needs a kind}"; shift 2 ;;
        --debs) DEBS_DIR="${2:?--debs needs a directory}"; shift 2 ;;
        --skip-build) SKIP_BUILD=1; shift ;;
        --hostname-prefix) HOSTNAME_PREFIX="${2:?--hostname-prefix needs a prefix}"; shift 2 ;;
        --user) NODE_USER="${2:?--user needs a name}"; shift 2 ;;
        --ssh-key) NODE_SSH_KEY_FILE="${2:?--ssh-key needs a file}"; shift 2 ;;
        --password) NODE_PASSWORD="${2:?--password needs a password}"; shift 2 ;;
        --wifi-ssid) WIFI_SSID="${2:?--wifi-ssid needs a network name}"; shift 2 ;;
        --wifi-country) WIFI_COUNTRY="${2:?--wifi-country needs a country code}"; shift 2 ;;
        --wifi-password-file) WIFI_PASSWORD_FILE="${2:?--wifi-password-file needs a file}"; shift 2 ;;
        --template) TEMPLATE=1; shift ;;
        --no-web-ui) WEB_UI=0; shift ;;
        --mac-model) MAC_MODEL=1; shift ;;
        --grow) GROW="${2:?--grow needs a size}"; shift 2 ;;
        --output) OUTPUT="${2:?--output needs a directory}"; shift 2 ;;
        -h | --help) usage; exit 0 ;;
        *) die "unknown option $1 (see --help)" ;;
    esac
done

if [ -z "$HOSTNAME_PREFIX" ]; then
    case "$ENTITY" in
        am824-aaf-bridge|am824-to-aaf-48k) HOSTNAME_PREFIX="statusbar-aaf-bridge" ;;
        none) HOSTNAME_PREFIX="statusbar" ;;
        *) HOSTNAME_PREFIX="statusbar-$ENTITY" ;;
    esac
fi
# A hostname label: letters, digits and hyphens, room left for -<N> (8 digits).
printf '%s' "$HOSTNAME_PREFIX" | grep -Eq '^[a-z0-9]([a-z0-9-]{0,52}[a-z0-9])?$' ||
    die "--hostname-prefix $HOSTNAME_PREFIX: lower-case letters, digits and hyphens, 1-54 characters"
[ "$MAC_MODEL" = 0 ] || [ "$ENTITY" = am824-aaf-bridge ] || die "--mac-model goes with --entity am824-aaf-bridge"
[ "$TEMPLATE" = 0 ] || [ -z "$NODE_USER$WIFI_SSID" ] || die "--template holds nobody's login or network: leave out --user and --wifi-ssid"
NODE_SSH_KEY=""
if [ -n "$NODE_USER" ]; then
    printf '%s' "$NODE_USER" | grep -Eq '^[a-z_][a-z0-9_-]{0,31}$' || die "--user $NODE_USER is not a valid user name"
    if [ -n "$NODE_SSH_KEY_FILE" ]; then
        [ -r "$NODE_SSH_KEY_FILE" ] || die "--ssh-key $NODE_SSH_KEY_FILE cannot be read"
        NODE_SSH_KEY=$(grep -E '^(ssh-|ecdsa-|sk-)' "$NODE_SSH_KEY_FILE" || true)
        [ -n "$NODE_SSH_KEY" ] || die "--ssh-key $NODE_SSH_KEY_FILE holds no public key"
    fi
    [ -n "$NODE_SSH_KEY" ] || [ -n "$NODE_PASSWORD" ] || die "--user needs --ssh-key or --password to log in with"
elif [ -n "$NODE_SSH_KEY_FILE" ] || [ -n "$NODE_PASSWORD" ]; then
    die "--ssh-key and --password go with --user"
fi

# The Wi-Fi password: the first line of --wifi-password-file, or typed here. It
# is never an option's value, which a process list and a shell history show.
read_wifi_password() {
    if [ -n "$WIFI_PASSWORD_FILE" ]; then
        [ -r "$WIFI_PASSWORD_FILE" ] || die "--wifi-password-file $WIFI_PASSWORD_FILE cannot be read"
        IFS= read -r WIFI_PASSWORD < "$WIFI_PASSWORD_FILE" || true  # a last line with no newline is still read
        WIFI_PASSWORD="${WIFI_PASSWORD%$'\r'}"
    else
        [ -t 0 ] || die "--wifi-ssid needs --wifi-password-file when there is no terminal to ask on"
        printf 'Password of the Wi-Fi network %s: ' "$WIFI_SSID" >&2
        IFS= read -rs WIFI_PASSWORD || true
        printf '\n' >&2
    fi
    # WPA's own rule: 8 to 63 printable ASCII characters, or the key as 64 hex digits.
    printf '%s' "$WIFI_PASSWORD" | LC_ALL=C grep -Eq '^([ -~]{8,63}|[0-9A-Fa-f]{64})$' ||
        die "the Wi-Fi password must be 8 to 63 printable ASCII characters, or 64 hex digits"
}

if [ -n "$WIFI_SSID" ]; then
    [ "$(printf '%s' "$WIFI_SSID" | wc -c | tr -d ' ')" -le 32 ] || die "--wifi-ssid is longer than 32 bytes"
    [ "$(printf '%s' "$WIFI_SSID" | LC_ALL=C tr -d '\000-\037\177')" = "$WIFI_SSID" ] || die "--wifi-ssid has a control character in it"
    printf '%s' "$WIFI_COUNTRY" | LC_ALL=C grep -Eq '^[A-Z]{2}$' || die "--wifi-ssid needs --wifi-country, two capital letters such as US"
    read_wifi_password
elif [ -n "$WIFI_COUNTRY" ] || [ -n "$WIFI_PASSWORD_FILE" ]; then
    die "--wifi-country and --wifi-password-file go with --wifi-ssid"
fi

# shellcheck source=pi5-image/root-podman.sh
. "$HERE/root-podman.sh"

sha256_of() {
    if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'
}

# Package builders: native on an arm64 host, cross-compiled on x86_64.
case "$(uname -m)" in
    arm64 | aarch64) BUILD_KIND="" ;;
    *) BUILD_KIND="-cross" ;;
esac

VARIANT_DIR="$ROOT/rtkernel/variants/$KERNEL_VARIANT"
[ -d "$VARIANT_DIR" ] || die "no rtkernel variant $KERNEL_VARIANT (rtkernel/variants/)"
command -v podman > /dev/null || die "podman is not installed"
# Before the builds: a host that cannot do the image step says so now.
root_podman_setup "the image step"
mkdir -p "$CACHE" "$OUTPUT"
OUTPUT="$(cd "$OUTPUT" && pwd)"
DEB_OUTPUT="${DEB_OUTPUT:-$ROOT/deb-output}"
export DEB_OUTPUT
export STATUSBAR_DEB_REVISION="${STATUSBAR_DEB_REVISION:-$(date -u +%Y%m%d%H%M%S)}"

# atdecc-control is its own repository beside the umbrella's submodules: clone it
# from where the umbrella came from when it is not here.
ensure_atdecc_control() {
    [ -d "$ROOT/atdecc-control/.git" ] && return 0
    local origin
    origin=$(git -C "$ROOT" remote get-url origin) || die "no atdecc-control checkout and no origin to clone it from"
    log "cloning atdecc-control from ${origin%/*}"
    git clone "${origin%/*}/atdecc-control.git" "$ROOT/atdecc-control"
}

# container-build.sh also builds any tree in the umbrella that carries its own
# scripts/container-build.sh, atdecc-control among them; the cross build does
# not look, so it is told.
build_packages() {
    ensure_atdecc_control
    log "statusbar packages (container-build$BUILD_KIND.sh)"
    "$ROOT/scripts/container-build$BUILD_KIND.sh"
    if [ -n "$BUILD_KIND" ]; then
        log "atdecc-control packages"
        "$ROOT/atdecc-control/scripts/container-build-cross.sh"
    fi
}

build_linuxptp4avb() {
    log "linuxptp4avb package"
    "$ROOT/linuxptp4avb/scripts/container-build.sh"
}

# The variant's linux-image package, built when out/ lacks it at the version
# build.conf pins.
kernel_deb() {
    local pkgver
    pkgver=$(sed -n 's/^KDEB_PKGVERSION=//p' "$VARIANT_DIR/build.conf")
    ls "$VARIANT_DIR"/out/linux-image-*_"${pkgver}"_arm64.deb 2>/dev/null | head -2 || true
}

build_kernel() {
    [ -n "$(kernel_deb)" ] && return 0
    log "kernel $KERNEL_VARIANT (rtkernel/build.sh)"
    "$ROOT/rtkernel/build.sh" "$KERNEL_VARIANT"
}

# The newest <dir>/<package>_*.deb by version. A package build can leave an
# older one beside it (the avb build does for statusbar-avb-wireshark); those
# are named and skipped. Call as an assignment, so a failure stops the script.
newest_deb() {
    local dir="$1" pkg="$2" all newest
    all=$(ls "$dir/${pkg}"_*.deb 2>/dev/null | sort -V || true)
    [ -n "$all" ] || die "no ${pkg}_*.deb in $dir"
    newest=$(printf '%s\n' "$all" | tail -1)
    printf '%s\n' "$all" | sed '$d' | while read -r old; do
        echo "note: skipping the older $(basename "$old")" >&2
    done
    printf '%s\n' "$newest"
}

STAGE=""
stage_packages() {
    local src="${DEBS_DIR:-$DEB_OUTPUT}" pkg f k
    STAGE="$CACHE/stage"
    rm -rf "$STAGE"
    mkdir -p "$STAGE"
    # linuxptp4avb depends on the statusbar variant of Debian's linuxptp package
    # (Provides: linuxptp-statusbar), which its build makes beside it: both come
    # from this tree's build, whatever --debs names.
    for pkg in $STATUSBAR_PACKAGES linuxptp4avb linuxptp; do
        case "$pkg" in linuxptp4avb | linuxptp) src="$DEB_OUTPUT" ;; esac
        f=$(newest_deb "$src" "$pkg")
        cp "$f" "$STAGE/"
    done
    case "$(basename "$f")" in
        linuxptp_*+statusbar*) ;;
        *) die "$(basename "$f") is not the statusbar variant of linuxptp (build linuxptp4avb, or drop --skip-build)" ;;
    esac
    k=$(kernel_deb)
    [ -n "$k" ] || die "no kernel package in $VARIANT_DIR/out (build it, or drop --skip-build)"
    [ "$(printf '%s\n' "$k" | wc -l | tr -d ' ')" -eq 1 ] || die "more than one kernel package in $VARIANT_DIR/out"
    cp "$k" "$STAGE/"
}

# One manifest line: where a source tree stands.
tree_line() {
    local d="$1" rev
    [ -d "$ROOT/$d/.git" ] || [ -f "$ROOT/$d/.git" ] || return 0
    rev=$(git -C "$ROOT/$d" describe --always --dirty --abbrev=12 2> /dev/null) \
        || rev="unknown (git describe failed)"
    printf '  %-15s %s\n' "$([ "$d" = . ] && echo umbrella || echo "$d")" "$rev"
}

# The trees this run built packages from, for the manifest. A package taken
# ready-made (--debs, --skip-build) carries no commit, so no tree is named for
# it: a tree may have moved since that package was built.
write_build_info() {
    local d
    {
        echo "sources (the umbrella gives the image scripts):"
        tree_line .
        if [ "$SKIP_BUILD" = 0 ]; then
            [ -n "$DEBS_DIR" ] || for d in core crypto audio avb atdecc-control; do tree_line "$d"; done
            tree_line linuxptp4avb
            tree_line rtkernel
        fi
        [ -n "$DEBS_DIR" ] && echo "statusbar packages from: $DEBS_DIR"
        [ "$SKIP_BUILD" = 1 ] && echo "kernel and linuxptp4avb: built by an earlier run (--skip-build)"
        [ "$SKIP_BUILD" = 1 ] && [ -z "$DEBS_DIR" ] && echo "statusbar packages: built by an earlier run (--skip-build)"
        true
    } > "$STAGE/build-info.txt"
}

fetch_base() {
    # shellcheck source=pi5-image/base.conf
    . "$HERE/base.conf"
    BASE_FILE="$CACHE/$BASE_NAME.img.xz"
    if [ -f "$BASE_FILE" ] && [ "$(sha256_of "$BASE_FILE")" = "$BASE_SHA256" ]; then
        return 0
    fi
    log "downloading $BASE_NAME"
    curl -fL --retry 3 --progress-bar -o "$BASE_FILE.partial" "$BASE_URL"
    [ "$(sha256_of "$BASE_FILE.partial")" = "$BASE_SHA256" ] || die "$BASE_NAME does not match base.conf's sha256"
    mv "$BASE_FILE.partial" "$BASE_FILE"
}

# Kernel arguments the variant adds to a stock cmdline.txt: its cmdline.txt minus
# what every Pi image already has (root, console, filesystem flags).
cmdline_additions() {
    tr ' ' '\n' < "$VARIANT_DIR/cmdline.txt" \
        | grep -vE '^(console=|root=|rootfstype=|fsck\.repair=|rootwait$|$)' | tr '\n' ' ' | sed 's/ $//'
}

assemble() {
    local kver suite kind out_name
    kver=$(basename "$(ls "$STAGE"/linux-image-*.deb)" | sed -E 's/^linux-image-(.+)_[^_]+_[^_]+\.deb$/\1/')
    suite=$(basename "$(ls "$STAGE"/statusbar-avb_*.deb)" | sed -E 's/^statusbar-avb_([^-]+)-.*/\1/')
    # An image that holds a network's key says so in its name, as does one to hand on.
    case "$TEMPLATE$WIFI_SSID" in
        0) kind="" ;;
        1) kind="-template" ;;
        *) kind="-wifi" ;;
    esac
    out_name="statusbar-pi5-$suite$kind-$(date -u +%Y%m%d%H%M)"
    log "tools container"
    root_podman build -q -t "$TOOLS_IMAGE" "$HERE" > /dev/null
    log "assembling $out_name (kernel $kver, base $BASE_NAME, entity $ENTITY, hostname $HOSTNAME_PREFIX-<N>, user ${NODE_USER:-none}, Wi-Fi ${WIFI_SSID:-off})"
    # The Wi-Fi password goes in on stdin: not in the process list, not on disk.
    printf '%s' "$WIFI_PASSWORD" | root_podman run --rm -i --privileged \
        -v "$HERE:/pi5:ro" \
        -v "$CACHE:/base:ro" \
        -v "$STAGE:/stage:ro" \
        -v "$OUTPUT:/out" \
        -e BASE_NAME="$BASE_NAME" \
        -e OUTPUT_NAME="$out_name" \
        -e GROW="$GROW" \
        -e KVER="$kver" \
        -e ENTITY="$ENTITY" \
        -e HOSTNAME_PREFIX="$HOSTNAME_PREFIX" \
        -e WEB_UI="$WEB_UI" \
        -e MAC_MODEL="$MAC_MODEL" \
        -e NODE_USER="$NODE_USER" \
        -e NODE_PASSWORD="$NODE_PASSWORD" \
        -e NODE_SSH_KEY="$NODE_SSH_KEY" \
        -e TEMPLATE="$TEMPLATE" \
        -e WIFI_SSID="$WIFI_SSID" \
        -e WIFI_COUNTRY="$WIFI_COUNTRY" \
        -e CMDLINE_ADD="$(cmdline_additions)" \
        "$TOOLS_IMAGE" bash /pi5/customize.sh
    root_podman_gives "$OUTPUT/$out_name".*
    log "image: $OUTPUT/$out_name.img.xz"
    cat "$OUTPUT/$out_name.img.xz.sha256"
}

if [ "$SKIP_BUILD" = 0 ]; then
    [ -n "$DEBS_DIR" ] || build_packages
    build_linuxptp4avb
    build_kernel
fi
stage_packages
write_build_info
fetch_base
assemble
