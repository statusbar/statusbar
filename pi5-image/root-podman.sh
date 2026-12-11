# shellcheck shell=bash
# How the image scripts reach a podman that runs as root. Sourced by
# build-pi5-image.sh and boot-test.sh: each runs a privileged container that
# loop-mounts an image's partitions, which a rootless podman cannot do. The
# script that sources this defines die().
#
#   root_podman_setup <what>  choose the way and try it, now. Called before
#                             anything slow, so a host that cannot do the step
#                             says so at the start and not after the builds.
#                             <what> names the step in the messages.
#   root_podman <args>        podman, as root
#   root_podman_gives <path>...  hand what the root container wrote to the
#                             caller, when the caller is not root
#
# The ways, in this order:
#   - a podman connection that runs as root, named by CONTAINER_CONNECTION. On
#     a Mac it defaults to the podman machine's root connection, so the machine
#     itself can stay rootless.
#   - this process, when it is root already.
#   - sudo, for these podman calls alone: everything else the script does stays
#     the caller's. sudo asks for the password in root_podman_setup, and is
#     kept from forgetting it while the script runs.

ROOT_PODMAN=()

root_podman() { "${ROOT_PODMAN[@]}" "$@"; }

# sudo forgets a password after some minutes, and the builds before the root
# step take longer than that. Renew it until the script is gone; a sudo set
# never to remember asks again at the root step, and nothing is lost by it.
root_podman_keep_sudo() {
    local script=$$
    (while kill -0 "$script" 2> /dev/null && sudo -n -v 2> /dev/null; do sleep 50; done) < /dev/null > /dev/null 2>&1 &
}

root_podman_setup() {
    local what="$1"
    case "$(uname -s)" in
        Darwin) CONTAINER_CONNECTION="${CONTAINER_CONNECTION-podman-machine-default-root}" ;;
        *) CONTAINER_CONNECTION="${CONTAINER_CONNECTION-}" ;;
    esac
    if [ -n "$CONTAINER_CONNECTION" ]; then
        ROOT_PODMAN=(podman --connection "$CONTAINER_CONNECTION")
    elif [ "$(id -u)" -eq 0 ]; then
        ROOT_PODMAN=(podman)
    else
        command -v sudo > /dev/null \
            || die "$what needs root and there is no sudo: run as root, or set CONTAINER_CONNECTION to a podman connection that runs as root"
        printf '%s needs root: podman runs through sudo for it, which may ask for your password now\n' "$what" >&2
        sudo -v || die "$what needs root, and sudo did not give it"
        ROOT_PODMAN=(sudo podman)
        root_podman_keep_sudo
    fi
    root_podman info > /dev/null 2>&1 || die "$what cannot reach podman as root: '${ROOT_PODMAN[*]} info' fails"
}

root_podman_gives() {
    [ "${ROOT_PODMAN[0]:-}" = sudo ] || return 0
    sudo chown "$(id -u):$(id -g)" "$@"
}
