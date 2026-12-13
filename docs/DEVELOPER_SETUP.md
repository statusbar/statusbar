<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# Setting up a development machine

What a machine needs to build this tree, run its tests, and make a commit
that CI will take, on Debian, Ubuntu, Raspberry Pi OS, Fedora and macOS.

One script does the installing and the checking:

```sh
git clone --recurse-submodules <url> statusbar
cd statusbar
./scripts/dev-setup.sh --install      # packages, the pinned clang-format, git hooks
./scripts/dev-setup.sh                # what this machine has and what it lacks
```

The second command is the one to come back to. It prints a line for each
thing below, `ok`, `note` or `MISSING`, with the command that fixes a missing
one, and exits 1 while something a build or a commit needs is missing.

The rest of this page says what each step is for, so that a step can be done
by hand, or skipped knowingly.

## 1. Distribution packages

```sh
./scripts/dev-setup.sh --packages     # print the install command for this machine
```

`--install` runs that command. It is `sudo apt-get install`, `sudo dnf
install` or `brew install`, chosen by the distribution in `/etc/os-release`
(a Fedora machine that also has `dpkg`, to build `.deb` packages on, installs
with `dnf`). The lists are in `scripts/dev-packages.sh`, and
`scripts/local-build-debs.sh --install-prereqs` reads the same file.

There are two lists.

- **What a build and its tests need.** Clang with libc++, lld, CMake, Ninja,
  ccache, Python 3 with `jsonschema`, and on Linux the development files of
  ALSA, libbpf, libxdp, libelf and zlib. It is the set the package builder
  image installs, so a native build sees what a container build sees.
  `STATUSBAR_TOOLCHAIN=gcc ./scripts/dev-setup.sh --packages` adds the GCC compiler.
- **What the checks beyond the build need.**
  - `clang-tidy` and the headers its plugins are built against. The house
    rules (a block of more than six statements, a `Status` cast to void with
    no comment) are a clang-tidy plugin, built from `core/tidy`, and a plugin
    has to be built against the headers of the clang-tidy that loads it. On
    Debian and Ubuntu the headers come with `libclang-dev`; on Fedora with
    `clang-tools-extra-devel`; with Homebrew they are part of `llvm`.
  - `podman`, for `scripts/container-build.sh` and
    `scripts/container-build-cross.sh`.
    Nothing else uses it.
  - On Debian and Ubuntu, `python3-venv`, for step 2.

A user with no right to `sudo` runs `./scripts/dev-setup.sh --install
--skip-packages` for steps 2 and 3, and asks for the packages.

On macOS the Xcode command line tools bring `git` and `python3`
(`xcode-select --install`), and Homebrew brings the toolchain: `llvm`,
`cmake`, `ninja`. The Linux-only parts (AF_XDP, BPF, ALSA) are left out of
the build there.

## 2. The pinned clang-format

`core/requirements-format.txt` pins one version of clang-format, and
`reformat.sh` refuses any other. A distribution's own clang-format is rarely
that version, and another version breaks lines differently in files nobody
touched.

`--install` gets the pinned one from PyPI:

- with `pipx` on the machine, `pipx install clang-format==<version>`;
- without, a venv of its own in `~/.local/share/statusbar-format` and a link
  at `~/.local/bin/clang-format`.

The pre-commit hook puts `~/.local/bin` first on its own `PATH`, so a commit
uses the pinned one whatever the shell's `PATH` says. To run `./scripts/reformat.sh`
by hand on a machine where another clang-format comes first:

```sh
CLANG_FORMAT=~/.local/bin/clang-format ./scripts/reformat.sh
```

`reformat.sh` also runs `cmake-format` and `ruff` when the machine has them.
Neither is pinned and neither is installed by the script; without them CMake
files and Python files are left as they are.

## 3. Git hooks

```sh
./scripts/install-hooks.sh            # what --install runs
```

It installs two hooks in the umbrella and in every submodule that is checked
out. Run it again after `git submodule update --init`.

- **pre-commit** runs the repository's formatter with `--check`
  (`reformat.sh` at a package's root, `scripts/reformat.sh` in the umbrella),
  then the house rules on the staged C++, for the lines the commit touches
  only. Until the plugin is built (step 5) the rules print a line that begins
  `NOT CHECKED` and let the commit through.
- **commit-msg** runs a commit check when the machine has one, at
  `~/.config/statusbar/check-commits.sh`. The check refuses a message with a
  line over 72 characters or a co-author trailer, an author that is not the
  project's, and certain words. It names those words, so it is not in this
  repository: project members are given the file. Without it the hook lets
  every message through. CI runs the same check on every branch, so a commit
  that would fail it is found there.

`./scripts/install-hooks.sh --functional` adds the functional tests to the
pre-commit hook; see the script's header.

A clone whose hooks were installed before the scripts moved into `scripts/`
needs them installed again. The old hook looks for the umbrella's formatter
in the top directory, finds none, and lets every umbrella commit through
unchecked. `./scripts/dev-setup.sh` reports such a hook as missing.

## 4. Git identity

```sh
git config --global user.name  'Your Name'
git config --global user.email 'you@example.org'
```

The script does not set it. A machine with none makes commits as
`user@hostname`, which the commit check refuses, on the machine when it has
the check and in CI when it does not.

## 5. The first build, and the plugin

```sh
./scripts/local-build.sh
cmake --build build --target statusbar-tidy-block-statements
```

`local-build.sh` configures `build/`, builds every library and runs the unit
and functional tests. The second command builds the clang-tidy plugin, which
is not part of the default build. From then on the pre-commit hook checks the
house rules, and `./scripts/dev-setup.sh` reports the plugin as built.

The plugin must match the clang-tidy that loads it. After a distribution
upgrade that brings another LLVM, build the target again.

To run the rules by hand on everything changed since a commit:

```sh
cd avb      # or core, crypto, audio: the repository the change is in
STATUSBAR_BLOCK_STATEMENTS_STRICT=1 sh ../core/check-block-statements.sh --since origin/main
```

`core/docs/BUILD_SYSTEM.md` describes the rules and the gate in full.

## What CI runs

The project's CI tests a change before it lands on `main`. Its gates, in
order:

1. the commit check, on every commit the branch adds;
2. `./scripts/local-build.sh`: the native build and all tests;
3. the house rules, on the lines the branch changes;
4. `./scripts/local-build-asan.sh`: the unit tests under AddressSanitizer;
5. `./scripts/container-build-cross.sh` and `./scripts/container-build.sh`: the arm64
   packages.

Gates 2 to 5 are commands in this repository, and a machine set up as above
runs each of them. Running 2 and 3 before pushing catches most of what CI
would.

## Tested on

`scripts/dev-setup.sh --install` and the check were run on fresh installs of Debian
13, Ubuntu 24.04, Ubuntu 26.04 and Fedora 44 (arm64 containers, as root), on
a Fedora Asahi Remix 44 laptop, and the check alone on macOS with Homebrew.
The clang-tidy plugin has been built and its tests run against LLVM 19, 22
and 23.

Not covered: RHEL and its rebuilds (the Fedora lists are used; some packages
there need EPEL or CRB), and Ubuntu releases whose clang is too old to build
the tree. `./scripts/local-build.sh` is the test of that.
