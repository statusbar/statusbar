#! /bin/sh
# Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com>
# SPDX-License-Identifier: MIT

# Install the pre-commit hook into the umbrella repo and every initialized
# submodule. The hook runs the repository's formatter with --check and
# refuses the commit if anything would be reformatted. A package keeps its
# formatter as reformat.sh at its root; the umbrella's is scripts/reformat.sh.
# The hook looks in both places each time it runs, so one clone can go back
# and forth across the commit that moved the umbrella's. A repository with no
# formatter when the hooks are installed (rtkernel, linuxptp4avb) gets a hook
# that does nothing. One that had a formatter then and has none in either
# place now fails the commit and says so: a format check that stops in
# silence is how unformatted code gets in.
#
# It then runs core's check-block-statements.sh on the staged C++ -- the
# house rule that bounds the statements in one block, enforced only on the
# lines a commit touches. The script lives in core and checks whichever repo
# the hook runs in; its absolute path is written into each hook here, so no
# hook guesses at a relative one. It exits 0 without checking when the
# clang-tidy plugin or a configured build directory is missing, so the hook
# stays quiet on a machine that has not built them.
#
# With --functional the hook also runs the repo's functional tests, with
# core's run-functional-tests.sh: the tests on real sockets and a real kernel.
# A build already runs them (local-build.sh, and so CI), so this step is off
# unless asked for. It runs when the staged change touches C++ or CMake and a
# configured build directory is there to run them from; without one the script
# says so and lets the commit through. STATUSBAR_SKIP_FUNCTIONAL_TESTS=1 skips
# it for one commit. Running install-hooks.sh again without the option takes
# the step back out.
#
# It also installs a commit-msg hook that runs a private commit check when
# the machine has one, at ~/.config/statusbar/check-commits.sh (or wherever
# STATUSBAR_COMMIT_CHECK names). The check refuses a commit whose author is
# not ours, whose message carries a co-author or session trailer or a line
# over 72 characters, or whose message or added lines name something that
# must stay out of the public mirrors. It lists those terms, so it is kept
# out of this repo; CI runs the same check on every branch. Without it the
# hook lets the commit through.
#
# Re-run after cloning or after `git submodule update --init`.

set -e

functional=0
case "${1:-}" in
    --functional) functional=1 ;;
    "") ;;
    *)
        echo "usage: $0 [--functional]" >&2
        exit 2
        ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GATE="$ROOT/core/check-block-statements.sh"
FUNCTIONAL="$ROOT/core/run-functional-tests.sh"

# The optional third step: the functional tests of the repo the hook runs in.
write_functional_step() {
    echo "# The functional tests of the repo this hook runs in (install-hooks.sh --functional)."
    printf "FUNCTIONAL='%s'\n" "$FUNCTIONAL"
    cat <<'EOF'
if [ -f "$FUNCTIONAL" ] && ! sh "$FUNCTIONAL"; then
    echo "" >&2
    echo "pre-commit: functional tests failed." >&2
    echo "Fix them, or commit once without them: STATUSBAR_SKIP_FUNCTIONAL_TESTS=1 git commit ..." >&2
    exit 1
fi
EOF
}

write_commit_msg_hook() {
    hooks_dir=$1
    mkdir -p "$hooks_dir"
    cat > "$hooks_dir/commit-msg" <<'EOF'
#! /bin/sh
# Installed by install-hooks.sh — edit there, not here.
# Runs the private commit check when this machine has one; see install-hooks.sh.
CHECK="${STATUSBAR_COMMIT_CHECK:-$HOME/.config/statusbar/check-commits.sh}"
[ -f "$CHECK" ] || exit 0
exec sh "$CHECK" --commit-msg "$1"
EOF
    chmod +x "$hooks_dir/commit-msg"
}

# Whether the repository at $1 has a formatter, in either place a hook looks.
has_formatter() {
    [ -f "$1/reformat.sh" ] || [ -f "$1/scripts/reformat.sh" ]
}

# write_hook <hooks dir> <repository dir>
write_hook() {
    hooks_dir=$1
    if has_formatter "$2"; then had_formatter=1; else had_formatter=0; fi
    mkdir -p "$hooks_dir"
    {
        cat <<'EOF'
#! /bin/sh
# Installed by install-hooks.sh — edit there, not here.
# Refuse the commit if the repository's formatter reports formatting drift.
EOF
        printf "HAD_FORMATTER=%s\n" "$had_formatter"
        cat <<'EOF'
# The formatter is reformat.sh at a package's root and scripts/reformat.sh in
# the umbrella; an older umbrella commit has it at the root too.
REFORMAT=""
for candidate in reformat.sh scripts/reformat.sh; do
    if [ -f "$candidate" ]; then
        REFORMAT=$candidate
        break
    fi
done
if [ -z "$REFORMAT" ]; then
    # Nothing to check in a repository that never had a formatter.
    [ "$HAD_FORMATTER" = 1 ] || exit 0
    echo "pre-commit: this repository had a formatter when the hooks were installed" >&2
    echo "and has none now, at reformat.sh or scripts/reformat.sh: the format check" >&2
    echo "cannot run. Install the hooks again from the umbrella" >&2
    echo "(scripts/install-hooks.sh) and commit again." >&2
    exit 1
fi
# The pinned formatters install via pipx into ~/.local/bin (see
# requirements-format.txt); prefer that over any newer system/brew copy.
PATH="$HOME/.local/bin:$PATH"
if ! sh "$REFORMAT" --check; then
    echo "" >&2
    echo "pre-commit: formatting check failed." >&2
    echo "Fix with 'sh $REFORMAT', restage, and commit again." >&2
    exit 1
fi
# The block-statements house rule, on the staged C++ only. The gate lives in
# core and checks the repo this hook runs in.
EOF
        printf "GATE='%s'\n" "$GATE"
        cat <<'EOF'
if [ -f "$GATE" ] && ! sh "$GATE"; then
    echo "" >&2
    echo "pre-commit: block-statements check failed." >&2
    echo "Split the block, or mark its brace with a reason, and restage." >&2
    exit 1
fi
EOF
        if [ "$functional" = 1 ]; then
            write_functional_step
        fi
    } > "$hooks_dir/pre-commit"
    chmod +x "$hooks_dir/pre-commit"
}

# The umbrella repo itself.
hooks_dir=$(git rev-parse --path-format=absolute --git-path hooks)
write_hook "$hooks_dir" .
write_commit_msg_hook "$hooks_dir"
echo "installed pre-commit and commit-msg hooks: . -> $hooks_dir"

# Every initialized submodule. --git-path resolves the .git-file indirection
# into .git/modules/<name>/hooks.
git config --file .gitmodules --get-regexp '^submodule\..*\.path$' \
    | while read -r _ sm; do
    if [ ! -e "$sm/.git" ]; then
        echo "skipping $sm: submodule not initialized"
        continue
    fi
    hooks_dir=$(git -C "$sm" rev-parse --path-format=absolute --git-path hooks)
    write_hook "$hooks_dir" "$sm"
    write_commit_msg_hook "$hooks_dir"
    echo "installed pre-commit and commit-msg hooks: $sm -> $hooks_dir"
done
