# Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com>
# SPDX-License-Identifier: MIT

# Sourced, not run: the distribution packages a machine needs to build and
# check this tree, named for the host's package family. One list for
# local-build-packages.sh --install-prereqs and for dev-setup.sh, so the two
# never tell a developer different things.
#
#   in:   STATUSBAR_TOOLCHAIN   clang (default) or gcc
#   out:  HOST_FAMILY   deb, rpm or none: whose package manager this host
#                       installs with
#         PREREQ_PKGS   what a build and its tests need: the same set the
#                       builder image (core/Containerfile) installs, so a
#                       native build sees what the container build sees
#         GATE_PKGS     what the checks beyond the build need: clang-tidy
#                       and the headers its plugin is built against (the
#                       house rules of core/check-block-statements.sh), a
#                       venv for the pinned formatter, and podman for the
#                       container builds
#         INSTALL_CMD   the command that installs a list of them, or empty
#         BREW_PKGS     on a host with neither family: what Homebrew brings
#
# A host with no package family (macOS, say) gets empty lists: it builds tgz
# only and brings its own tools, and BREW_PKGS names them for dev-setup.sh.
#
# The family is the distribution's, read from /etc/os-release, and not
# whichever of dpkg and rpm happens to be installed: a Fedora machine that
# has dpkg, to build .deb packages on, still installs with dnf.

HOST_FAMILY=none
if [ "$(uname -s)" = Linux ]; then
  _ids=""
  if [ -r /etc/os-release ]; then
    _ids=$(. /etc/os-release && echo "${ID:-} ${ID_LIKE:-}")
  fi
  case " $_ids " in
    *" debian "* | *" ubuntu "*) HOST_FAMILY=deb ;;
    *" fedora "* | *" rhel "* | *" centos "*) HOST_FAMILY=rpm ;;
    *)
      if command -v apt-get >/dev/null 2>&1; then
        HOST_FAMILY=deb
      elif command -v dnf >/dev/null 2>&1; then
        HOST_FAMILY=rpm
      fi
      ;;
  esac
fi

BREW_PKGS=""
case "$HOST_FAMILY" in
  deb)
    PREREQ_PKGS="clang clang-tools lld libc++-dev libc++abi-dev libclang-rt-dev \
cmake ninja-build ccache pkg-config dpkg-dev file ca-certificates git \
python3 python3-jsonschema libasound2-dev libbpf-dev libxdp-dev libelf-dev zlib1g-dev"
    # The plugin's headers (clang-tidy/ClangTidyCheck.h) come with
    # libclang-dev, under the prefix of the clang-tidy it names.
    GATE_PKGS="clang-tidy libclang-dev llvm-dev python3-venv podman"
    INSTALL_CMD="sudo apt-get install -y --no-install-recommends"
    ;;
  rpm)
    # zlib: Fedora >= 40 ships zlib-ng-compat-devel, older Fedora and RHEL
    # ship zlib-devel; either satisfies pkg-config's zlib.
    _zlib="zlib-devel"
    if command -v dnf >/dev/null 2>&1 && dnf -q list --available zlib-ng-compat-devel >/dev/null 2>&1; then
      _zlib="zlib-ng-compat-devel"
    fi
    PREREQ_PKGS="clang clang-tools-extra lld libcxx-devel libcxxabi-devel compiler-rt \
cmake ninja-build ccache pkgconf-pkg-config rpm-build file git \
python3 python3-jsonschema alsa-lib-devel libbpf-devel libxdp-devel elfutils-libelf-devel $_zlib"
    GATE_PKGS="clang-tools-extra-devel clang-devel llvm-devel podman"
    INSTALL_CMD="sudo dnf install -y"
    ;;
  *)
    # No package manager to drive; the missing-tools report of each script
    # names what to install by hand (on macOS the Xcode command line tools
    # bring clang, git and python3; Homebrew brings the rest, and its llvm
    # is the toolchain, with clang-tidy and the plugin's headers in it).
    PREREQ_PKGS=""
    GATE_PKGS=""
    INSTALL_CMD=""
    BREW_PKGS="llvm cmake ninja"
    ;;
esac

case "${STATUSBAR_TOOLCHAIN:-clang}:$HOST_FAMILY" in
  gcc:deb) PREREQ_PKGS="$PREREQ_PKGS g++" ;;
  gcc:rpm) PREREQ_PKGS="$PREREQ_PKGS gcc-c++" ;;
esac
