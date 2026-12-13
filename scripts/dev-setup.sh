#! /bin/sh
# Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com>
# SPDX-License-Identifier: MIT

# Set up a development machine for this tree, or say what it still lacks.
#
#   ./scripts/dev-setup.sh              check: one line for each thing a
#                                       developer's machine needs, and how to
#                                       get what is missing
#   ./scripts/dev-setup.sh --install    install what can be installed, then check
#   ./scripts/dev-setup.sh --packages   print the package install command for
#                                       this machine and do nothing
#
#   --skip-packages   with --install: leave the distribution packages alone
#                     (no sudo), and do the rest
#
# --install does three things, each safe to repeat:
#
#   1. The distribution packages: what a build and its tests need, and what
#      the checks beyond the build need (clang-tidy with the headers its
#      plugin is built against, podman for the container builds). The lists
#      are in dev-packages.sh. It runs sudo apt-get or sudo dnf; on macOS it
#      runs brew for the toolchain.
#   2. The pinned clang-format (core/requirements-format.txt). The version a
#      distribution ships is rarely the pinned one, and another version
#      reformats files nobody touched. With pipx it is `pipx install`;
#      without, a venv of its own under ~/.local/share/statusbar-format and
#      a link in ~/.local/bin.
#   3. The git hooks of the umbrella and every submodule (install-hooks.sh).
#
# It does not set your git identity, build anything, or install the private
# commit check: the check names what it keeps out, so it is handed over, not
# published. The check at the end says what is left to do by hand.
#
# Exit status: 0 when nothing a commit or a build needs is missing, 1 when
# something is. docs/DEVELOPER_SETUP.md is the long form of this header.

set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

mode=check
skip_packages=0
for arg in "$@"; do
    case "$arg" in
        --check) mode=check ;;
        --install) mode=install ;;
        --packages) mode=packages ;;
        --skip-packages) skip_packages=1 ;;
        -h | --help)
            sed -n '5,/^set -eu/{/^set -eu/d;s/^# \{0,1\}//;p;}' "$0"
            exit 0
            ;;
        *)
            echo "usage: $0 [--check | --install [--skip-packages] | --packages]" >&2
            exit 2
            ;;
    esac
done

# shellcheck source=scripts/dev-packages.sh
. "$ROOT/scripts/dev-packages.sh"

# ---- the package command ----------------------------------------------------

# The install command as this user must run it: root needs no sudo, and a
# container image often has none.
install_cmd() {
    if [ "$(id -u)" = 0 ]; then
        printf '%s\n' "${INSTALL_CMD#sudo }"
    else
        printf '%s\n' "$INSTALL_CMD"
    fi
}

packages_line() {
    if [ -n "$INSTALL_CMD" ]; then
        echo "$(install_cmd) $PREREQ_PKGS $GATE_PKGS"
    elif command -v brew >/dev/null 2>&1; then
        echo "brew install $BREW_PKGS"
    else
        echo ""
    fi
}

if [ "$mode" = packages ]; then
    line=$(packages_line)
    if [ -z "$line" ]; then
        echo "dev-setup: no package manager this script knows (apt-get, dnf, brew)." >&2
        echo "dev-setup: docs/DEVELOPER_SETUP.md lists what the tree needs." >&2
        exit 1
    fi
    echo "$line"
    exit 0
fi

# ---- the pinned formatter ---------------------------------------------------

FORMAT_REQUIREMENTS="$ROOT/core/requirements-format.txt"
FORMAT_VENV="${XDG_DATA_HOME:-$HOME/.local/share}/statusbar-format"
LOCAL_BIN="$HOME/.local/bin"

# The version core/requirements-format.txt pins, or nothing when core is not
# checked out yet.
pinned_clang_format() {
    [ -f "$FORMAT_REQUIREMENTS" ] || return 0
    sed -n 's/^clang-format==\([0-9][0-9.]*\).*/\1/p' "$FORMAT_REQUIREMENTS" | head -n 1
}

# The version of a clang-format, or nothing when there is no such program.
version_of() {
    command -v "$1" >/dev/null 2>&1 || return 0
    "$1" --version 2>/dev/null | sed -n 's/.*version \([0-9][0-9.]*\).*/\1/p' | head -n 1
}

# The version of the clang-format reformat.sh would run from this shell.
found_clang_format() { version_of "${CLANG_FORMAT:-clang-format}"; }

# The version of the one in ~/.local/bin, which the pre-commit hook puts
# first on its own PATH whatever the shell's PATH says.
local_clang_format() { version_of "$LOCAL_BIN/clang-format"; }

install_clang_format() {
    want=$(pinned_clang_format)
    if [ -z "$want" ]; then
        echo "dev-setup: core is not checked out, so the pinned clang-format is not known; skipped"
        return 0
    fi
    if [ "$(found_clang_format)" = "$want" ] || [ "$(local_clang_format)" = "$want" ]; then
        echo "dev-setup: clang-format $want is already installed"
        return 0
    fi
    if command -v pipx >/dev/null 2>&1; then
        echo "=== installing clang-format $want (pipx) ==="
        pipx install --force "clang-format==$want"
        return 0
    fi
    echo "=== installing clang-format $want (venv $FORMAT_VENV) ==="
    python3 -m venv "$FORMAT_VENV"
    "$FORMAT_VENV/bin/pip" install --quiet --disable-pip-version-check -r "$FORMAT_REQUIREMENTS"
    mkdir -p "$LOCAL_BIN"
    ln -sf "$FORMAT_VENV/bin/clang-format" "$LOCAL_BIN/clang-format"
}

# ---- install ----------------------------------------------------------------

install_packages() {
    if [ -n "$INSTALL_CMD" ]; then
        echo "=== installing packages ($(install_cmd)) ==="
        if [ "$HOST_FAMILY" = deb ]; then
            # A machine that has never run it has no package lists to install from.
            # shellcheck disable=SC2046
            $(install_cmd | sed 's/ install .*/ update/')
        fi
        # shellcheck disable=SC2046,SC2086
        $(install_cmd) $PREREQ_PKGS $GATE_PKGS
    elif command -v brew >/dev/null 2>&1; then
        echo "=== installing packages (brew) ==="
        # shellcheck disable=SC2086
        brew install $BREW_PKGS
    else
        echo "dev-setup: no package manager this script knows; the check below names what is missing"
    fi
}

install_hooks() {
    if [ ! -f "$ROOT/core/check-block-statements.sh" ]; then
        echo "dev-setup: the submodules are not checked out; hooks not installed"
        echo "dev-setup:   git submodule update --init --recursive   then run this again"
        return 0
    fi
    if ! git rev-parse --git-dir >/dev/null 2>&1; then
        echo "dev-setup: not a git checkout; hooks not installed"
        return 0
    fi
    echo "=== installing git hooks ==="
    sh "$ROOT/scripts/install-hooks.sh"
}

if [ "$mode" = install ]; then
    [ "$skip_packages" = 1 ] || install_packages
    install_clang_format
    install_hooks
    echo
fi

# ---- check ------------------------------------------------------------------

missing=0
ok() { printf '  ok       %s\n' "$1"; }
note() { printf '  note     %s\n' "$1"; }
lacks() {
    printf '  MISSING  %s\n' "$1"
    [ -z "${2:-}" ] || printf '           %s\n' "$2"
    missing=1
}

have() { command -v "$1" >/dev/null 2>&1; }

# The Homebrew LLVM is not on PATH; the clang toolchain file finds it by its
# prefix, and so does this check.
BREW_LLVM=""
if [ "$HOST_FAMILY" = none ] && have brew; then
    BREW_LLVM=$(brew --prefix llvm 2>/dev/null || true)
fi
tool_path() {
    if [ -n "$BREW_LLVM" ] && [ -x "$BREW_LLVM/bin/$1" ]; then
        echo "$BREW_LLVM/bin/$1"
    else
        command -v "$1" 2>/dev/null || true
    fi
}

check_tool() {
    if have "$1"; then
        ok "$1"
    else
        lacks "$1" "$2"
    fi
}

check_build_tools() {
    echo "Build:"
    line=$(packages_line)
    hint="${line:+$0 --install, or: $line}"
    for tool in git cmake ninja python3; do
        check_tool "$tool" "$hint"
    done
    clangxx=$(tool_path clang++)
    if [ -z "$clangxx" ]; then
        lacks "clang++" "$hint"
    elif printf '#include <vector>\nint main(){}\n' | "$clangxx" -stdlib=libc++ -x c++ -fsyntax-only - >/dev/null 2>&1; then
        ok "clang++ with libc++ ($("$clangxx" --version | sed -n '1s/.*version \([0-9.]*\).*/\1/p'))"
    else
        lacks "libc++ for clang++" "$hint"
    fi
    case "$HOST_FAMILY" in
        deb | rpm) check_linux_libraries "$hint" ;;
    esac
}

# The Linux-only backends (ALSA audio, AF_XDP networking) and what an avb
# test reads its schema with.
check_linux_libraries() {
    if ! have pkg-config; then
        lacks "pkg-config" "$1"
        return 0
    fi
    for lib in alsa libbpf libxdp libelf zlib; do
        if pkg-config --exists "$lib" 2>/dev/null; then
            ok "$lib development files"
        else
            lacks "$lib development files" "$1"
        fi
    done
    if python3 -c 'import jsonschema' 2>/dev/null; then
        ok "python3 jsonschema"
    else
        lacks "python3 jsonschema" "$1"
    fi
}

check_gate_tools() {
    echo "House rules and container builds:"
    line=$(packages_line)
    hint="${line:+$0 --install, or: $line}"
    tidy=$(tool_path clang-tidy)
    if [ -z "$tidy" ]; then
        lacks "clang-tidy" "$hint"
    else
        check_tidy_headers "$tidy" "$hint"
    fi
    if have podman; then
        ok "podman"
    else
        note "no podman: the container builds (container-build.sh) need it, nothing else does"
    fi
}

# The plugin is built against the headers of the clang-tidy that loads it:
# <prefix>/bin/clang-tidy -> <prefix>/include/clang-tidy (core/cmake/clang_tidy.cmake).
check_tidy_headers() {
    real=$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1" 2>/dev/null || echo "$1")
    prefix=$(dirname "$(dirname "$real")")
    if [ -f "$prefix/include/clang-tidy/ClangTidyCheck.h" ]; then
        ok "clang-tidy and its plugin headers ($("$1" --version | sed -n 's/.*version \([0-9.]*\).*/\1/p' | head -n 1))"
    else
        lacks "clang-tidy plugin headers (clang-tidy/ClangTidyCheck.h under $prefix/include)" "$2"
    fi
}

check_formatter() {
    echo "Formatting:"
    want=$(pinned_clang_format)
    found=$(found_clang_format)
    if [ -z "$want" ]; then
        note "core is not checked out, so the pinned clang-format is not known"
    elif [ "$found" = "$want" ]; then
        ok "clang-format $want (the pinned version)"
    elif [ "$(local_clang_format)" = "$want" ]; then
        ok "clang-format $want in $LOCAL_BIN (the pinned version; the pre-commit hook looks there first)"
        note "clang-format on PATH is ${found:-absent}: by hand, run CLANG_FORMAT=$LOCAL_BIN/clang-format ./scripts/reformat.sh,"
        note "  or put $LOCAL_BIN first on PATH"
    else
        lacks "clang-format $want${found:+: the one on PATH is $found}" \
            "$0 --install --skip-packages, or: pipx install clang-format==$want"
    fi
    check_optional_formatter cmake-format "CMake files"
    check_optional_formatter ruff "Python files"
}

# reformat.sh runs these two when the machine has them and is silent when
# it does not; neither is pinned.
check_optional_formatter() {
    if have "$1"; then
        ok "$1"
    else
        note "no $1: reformat.sh leaves $2 as they are"
    fi
}

check_hooks() {
    echo "Commits:"
    hooks=$(git rev-parse --git-path hooks 2>/dev/null || true)
    if [ -z "$hooks" ]; then
        note "not a git checkout: no hooks to look for"
    elif ! grep -q 'install-hooks.sh' "$hooks/pre-commit" 2>/dev/null || [ ! -f "$hooks/commit-msg" ]; then
        lacks "git hooks" "./scripts/install-hooks.sh (after: git submodule update --init --recursive)"
    elif ! grep -q 'scripts/reformat.sh' "$hooks/pre-commit"; then
        # A hook written before the formatter moved looks for it at the root
        # alone, finds nothing there, and lets every commit through.
        lacks "git hooks from before the scripts moved: the format check no longer runs" "./scripts/install-hooks.sh"
    else
        ok "git hooks (pre-commit, commit-msg)"
    fi
    if [ -n "$(git config --get user.name 2>/dev/null || true)" ] && [ -n "$(git config --get user.email 2>/dev/null || true)" ]; then
        ok "git identity: $(git config --get user.name) <$(git config --get user.email)>"
    else
        lacks "git identity" "git config --global user.name '...' && git config --global user.email '...'"
    fi
    check_commit_check
}

check_commit_check() {
    private="${STATUSBAR_COMMIT_CHECK:-$HOME/.config/statusbar/check-commits.sh}"
    if [ -f "$private" ]; then
        ok "private commit check ($private)"
    else
        note "no private commit check at $private: the commit-msg hook lets every message through, and CI still checks"
    fi
}

check_first_build() {
    echo "After the first build:"
    plugin=$(find "$ROOT/build" -maxdepth 2 -name 'statusbar-tidy-block-statements.so' 2>/dev/null | head -n 1)
    if [ -n "$plugin" ]; then
        ok "tidy plugin built ($plugin)"
    elif [ -f "$ROOT/build/compile_commands.json" ]; then
        note "the tidy plugin is not built, so the pre-commit rules say NOT CHECKED:"
        note "  cmake --build build --target statusbar-tidy-block-statements"
    else
        note "nothing built yet, so the pre-commit rules say NOT CHECKED:"
        note "  ./scripts/local-build.sh && cmake --build build --target statusbar-tidy-block-statements"
    fi
}

check_build_tools
check_gate_tools
check_formatter
check_hooks
check_first_build

echo
if [ "$missing" = 1 ]; then
    echo "dev-setup: something is missing (see MISSING above)."
    exit 1
fi
echo "dev-setup: this machine has what a build and a commit need."
