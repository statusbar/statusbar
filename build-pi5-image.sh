#!/usr/bin/env bash
# Build a Raspberry Pi 5 SD-card image: the statusbar packages, the realtime
# kernel and linuxptp4avb, installed into a pinned Raspberry Pi OS Lite image
# (arm64, Debian trixie). gptp and the selected AVB entity start at first boot.
# The .img.xz in image-output/ is written to a card with Raspberry Pi Imager
# ("Use custom") or xzcat | dd. See pi5-image/README.md.
#
# Usage: ./build-pi5-image.sh [options]
#   --kernel <variant>  rtkernel variant (default 6.12.90-nohzfull-rt+)
#   --entity <kind>     the AVB entity the card runs (default tone-generator;
#                       none for no entity); on the card,
#                       `statusbar-avb-entity list` and `set <kind>` change it
#   --debs <dir>        take the statusbar packages from <dir>, e.g. the .debs
#                       of a CI run, instead of building them
#   --skip-build        build nothing: use deb-output/ and the kernel already in
#                       rtkernel/variants/<variant>/out/
#   --grow <size>       space added to the root filesystem (default 2G)
#   --output <dir>      where the image goes (default image-output/)
#   -h, --help          this text
#
# Needs podman. Packages build in containers as usual. The image itself is
# assembled in a privileged container, since it loop-mounts the image's
# partitions: on a Mac that container runs on the podman machine's root
# connection (CONTAINER_CONNECTION, default podman-machine-default-root), so
# the machine itself can stay rootless; on Linux run this script as root.
# The container and the image's chroot are arm64: native on an arm64 host,
# through qemu-user binfmt elsewhere.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERE="$ROOT/pi5-image"
KERNEL_VARIANT="6.12.90-nohzfull-rt+"
ENTITY="tone-generator"
DEBS_DIR=""
SKIP_BUILD=0
GROW="2G"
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
        --grow) GROW="${2:?--grow needs a size}"; shift 2 ;;
        --output) OUTPUT="${2:?--output needs a directory}"; shift 2 ;;
        -h | --help) usage; exit 0 ;;
        *) die "unknown option $1 (see --help)" ;;
    esac
done

case "$(uname -s)" in
    Darwin) CONTAINER_CONNECTION="${CONTAINER_CONNECTION-podman-machine-default-root}" ;;
    *) CONTAINER_CONNECTION="${CONTAINER_CONNECTION-}" ;;
esac
root_podman() {
    if [ -n "$CONTAINER_CONNECTION" ]; then
        podman --connection "$CONTAINER_CONNECTION" "$@"
    else
        [ "$(id -u)" -eq 0 ] || die "the image step needs root: run as root, or set CONTAINER_CONNECTION"
        podman "$@"
    fi
}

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
    "$ROOT/container-build$BUILD_KIND.sh"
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
    for pkg in $STATUSBAR_PACKAGES linuxptp4avb; do
        [ "$pkg" = linuxptp4avb ] && src="$DEB_OUTPUT"
        f=$(newest_deb "$src" "$pkg")
        cp "$f" "$STAGE/"
    done
    k=$(kernel_deb)
    [ -n "$k" ] || die "no kernel package in $VARIANT_DIR/out (build it, or drop --skip-build)"
    [ "$(printf '%s\n' "$k" | wc -l | tr -d ' ')" -eq 1 ] || die "more than one kernel package in $VARIANT_DIR/out"
    cp "$k" "$STAGE/"
}

# Where each source tree stood, for the manifest.
write_build_info() {
    local d
    {
        echo "sources:"
        for d in . core crypto audio avb atdecc-control linuxptp4avb rtkernel; do
            if [ -d "$ROOT/$d/.git" ] || [ -f "$ROOT/$d/.git" ]; then
                printf '  %-15s %s\n' "$([ "$d" = . ] && echo umbrella || echo "$d")" \
                    "$(git -C "$ROOT/$d" describe --always --dirty --abbrev=12)"
            fi
        done
        [ -n "$DEBS_DIR" ] && echo "statusbar packages from: $DEBS_DIR"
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
    local kver suite out_name
    kver=$(basename "$(ls "$STAGE"/linux-image-*.deb)" | sed -E 's/^linux-image-(.+)_[^_]+_[^_]+\.deb$/\1/')
    suite=$(basename "$(ls "$STAGE"/statusbar-avb_*.deb)" | sed -E 's/^statusbar-avb_([^-]+)-.*/\1/')
    out_name="statusbar-pi5-$suite-$(date -u +%Y%m%d%H%M)"
    log "tools container"
    root_podman build -q -t "$TOOLS_IMAGE" "$HERE" > /dev/null
    log "assembling $out_name (kernel $kver, base $BASE_NAME, entity $ENTITY)"
    root_podman run --rm --privileged \
        -v "$HERE:/pi5:ro" \
        -v "$CACHE:/base:ro" \
        -v "$STAGE:/stage:ro" \
        -v "$OUTPUT:/out" \
        -e BASE_NAME="$BASE_NAME" \
        -e OUTPUT_NAME="$out_name" \
        -e GROW="$GROW" \
        -e KVER="$kver" \
        -e ENTITY="$ENTITY" \
        -e CMDLINE_ADD="$(cmdline_additions)" \
        "$TOOLS_IMAGE" bash /pi5/customize.sh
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
