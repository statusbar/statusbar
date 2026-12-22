# statusbar

C++23 libraries and tools for audio over a network with shared time:

- IEEE 1722 audio and clock streams (AAF, AM824, CRF);
- IEEE 1722.1 discovery, control and connections, with the Milan profile;
- IEEE 802.1AS time;
- IEEE 802.1Q stream reservation (MSRP, MVRP).

This repository pins the libraries (core, crypto, audio, avb) and the platform
pieces (rtkernel, linuxptp4avb, zephyr) as submodules, and builds the
libraries as one CMake project. You get the libraries and their tests,
command-line entities and controllers, .deb, .rpm and .tar.gz packages, and an
SD-card image that boots a Raspberry Pi 5 into a working AVB node.

- Build and test: `git clone --recursive https://codeberg.org/statusbar/statusbar.git`,
  then `./scripts/local-build.sh` (Clang and libc++; `./scripts/local-build-gcc.sh` for GCC
  and libstdc++).
- Packages: `./scripts/container-build.sh`.
- Raspberry Pi 5 image: `./scripts/build-pi5-image.sh`.

Read next: [Building](#building), [pi5-image/README.md](pi5-image/README.md),
the release notes in [docs/releases/](docs/releases/), and each submodule's
README.

Everything here also lives under
[**codeberg.org/statusbar**](https://codeberg.org/statusbar).

— Jeff Koftinoff · California · <https://avb.statusbar.com/>

---

## Quick start

Start here. This umbrella is the entry point — it pulls in every library and
tool as a submodule and builds them as one project. Clang with libc++ is the
default toolchain, and `scripts/local-build.sh` applies it automatically; GCC with
libstdc++ builds too (`./scripts/local-build-gcc.sh`). See
[Prerequisites](#prerequisites) to install them.

```sh
# Clone everything (libraries + platform tooling are git submodules)
git clone --recursive https://codeberg.org/statusbar/statusbar.git
cd statusbar

# Build every library + run the full test suite (into ./build): the unit tests,
# then the functional tests; STATUSBAR_SKIP_FUNCTIONAL_TESTS=1 leaves those out
./scripts/local-build.sh

# The same build and tests under a sanitizer, each in its own build dir
./scripts/local-build-asan.sh                       # AddressSanitizer, into ./build-asan
./scripts/local-build-ubsan.sh                      # UndefinedBehaviorSanitizer, into ./build-ubsan
STATUSBAR_SANITIZER=tsan ./scripts/local-build.sh   # ThreadSanitizer, into ./build-tsan
./scripts/container-sanitize.sh asan                # on Linux, in the Debian builder container

# Fuzzing (Linux; libFuzzer is on by default with Clang)
BUILD_DIR=build-fuzz ./scripts/local-build.sh -DENABLE_FUZZING=ON
cmake --build build-fuzz --target fuzz-smoke   # run each *_fuzzer once
cmake --build build-fuzz --target fuzz-all     # ~30s-per-fuzzer campaign

# Code coverage (HTML report under build-cov/)
BUILD_DIR=build-cov ./scripts/local-build.sh -DENABLE_COVERAGE=ON
cmake --build build-cov --target coverage-html

# Format the whole tree (use --check in CI)
./scripts/reformat.sh
```

Everything above is expanded — prerequisites, IDE setup, Debian packaging — in
[**Building**](#building) below. Each submodule also has its own README for
working on that library standalone.

---

## The stack

The libraries layer cleanly: `core` is the foundation, `crypto` and `audio`
build on it, and `avb` ties everything together into a full AVB/TSN
implementation.

| Repository | Language | What it is |
| --- | --- | --- |
| [**avb**](https://codeberg.org/statusbar/avb) | C++23 | AVB/TSN protocol family — the flagship project (see below). |
| [**audio**](https://codeberg.org/statusbar/audio) | C++23 | Audio toolkit: DSP primitives, real-time data-flow engine, low-latency cross-platform audio I/O, SMPTE timecode, MIDI, and Open Sound Control. |
| [**crypto**](https://codeberg.org/statusbar/crypto) | C++23 | Cryptography toolkit: AES (block, CBC, GCM, GCM-SIV, SIV, CMAC), SHA-2, POLYVAL, HKDF/KDF2, Curve25519 (X25519/Ed25519), NIST P-256 (ECDH/ECDSA), ECIES, HPKE and PKCS#8, using ARMv8 or x86-64 crypto instructions when the CPU has them and portable constant-time code otherwise. Everything in it is classical cryptography; none of it is post-quantum. |
| [**core**](https://codeberg.org/statusbar/core) | C++23 | Foundational utilities: error handling, zero-copy buffers, IEEE and networking primitives, raw Ethernet and a reactor, typed clocks and real-time timers, state machines, inter-thread communication, logging, an HTTP/WebSocket server, and terminal UI. |
| [**atdecc-control**](https://codeberg.org/statusbar/atdecc-control) | C++23 | An IEEE 1722.1 controller with a web UI (`statusbar-widget-bridge`) and device proxies. It is its own repository, cloned beside the submodules rather than pinned as one; `build-pi5-image.sh` clones it when it is missing. |

## Platform & tooling

The hardware and OS layer for running this stack on Raspberry Pi 5 and
microcontrollers.

| Repository | Language | What it is |
| --- | --- | --- |
| [**rtkernel**](https://codeberg.org/statusbar/rtkernel) | Shell | Scripts that build a real-time (PREEMPT_RT) Linux kernel for the Raspberry Pi 5 as Debian packages, with isolated CPU cores. |
| [**linuxptp4avb**](https://codeberg.org/statusbar/linuxptp4avb) | Shell | A Debian package that runs `ptp4l` as an IEEE 802.1AS (gPTP) port for AVB. Its profile follows any better grandmaster and serves time, at a low priority, when there is none. |
| [**zephyr**](https://codeberg.org/statusbar/zephyr) | C++, CMake | Zephyr RTOS example applications for the statusbar libraries, including a minimal AVB entity with one talker and one listener. |

---

## About avb

[`statusbar/avb`](https://codeberg.org/statusbar/avb) is a C++23 implementation
of the AVB/TSN (Audio Video Bridging / Time-Sensitive Networking) protocol
family:

- **IEEE 1722** — AVTP audio transport
- **IEEE 1722.1** — ATDECC device discovery, control, and connection management,
  with the Milan v1.3 profile beside the base standard
- **IEEE 802.1AS** — gPTP time synchronisation
- **IEEE 802.1Q** — MSRP/MVRP stream reservation

It ships protocol modules (`avtp`, `atdecc`, `gptp`, `srp`, and the integrated
`nanoavb` entity stack) plus a broad set of command-line tools: ATDECC
controllers and monitors, a Linux gPTP slave and NTP-SHM bridge, AVTP
capture/replay/decode utilities, and turn-key AVB audio entities (audio I/O,
a tone generator, and an AM824 <-> AAF bridge). It also
includes AVB/TSN-adjacent networking and measurement tooling — `udptun`
(gPTP-timestamped UDP framework), `owlm` (one-way latency measurement), a
`stun` client/server (RFC 8489), and `netdump` (AVB/AVTP-aware packet capture).

---

## Cloning everything

Every project is included here as a git submodule, so a recursive clone of this
umbrella pulls them all:

```sh
git clone --recursive https://codeberg.org/statusbar/statusbar.git
```

Already cloned without `--recursive`? Pull the submodules with:

```sh
git submodule update --init --recursive
```

---

## Building

The four C++ libraries (`core`, `crypto`, `audio`, `avb`) build together as a
single aggregate CMake project, so you can open the umbrella as one project in
your IDE. The build uses Clang with libc++ by default; the bundled toolchain file
picks the compiler up automatically.

The umbrella's own scripts are in `scripts/`: the builds, the package and
container builds, the image build, the formatter, the hook installer and the
machine setup. Each finds the repository from where it is, so it runs the
same from any directory. Up to 3.2.0 they sat in the top directory, under
the same names.

> **The toolchain file is required.** `cmake/toolchain-clang.cmake` defines the
> shared build helpers (fuzzing, coverage, clang-tidy, sanitizers). A plain
> `cmake -S .` without it will fail with `Unknown CMake command
> "statusbar_register_fuzz_targets"`.

### Prerequisites

- **macOS:** Homebrew LLVM (`brew install llvm`) for Clang + libc++, plus
  `brew install cmake ninja`. Linux-only components (AF_XDP, BPF) are compiled
  out automatically.
- **GCC:** `./scripts/local-build-gcc.sh` (or `STATUSBAR_TOOLCHAIN=gcc`) builds with
  GCC and libstdc++. That toolchain builds C++26 and needs GCC 15 or newer;
  with GCC 14, add `-DSTATUSBAR_CXX_STANDARD=23`.
- **Debian, Ubuntu, Raspberry Pi OS, Fedora:** one script installs the
  distribution's toolchain and development libraries, the pinned
  clang-format and the git hooks, and says what a machine still lacks:
  ```sh
  ./scripts/dev-setup.sh --install      # sudo apt-get or sudo dnf, then the rest
  ./scripts/dev-setup.sh                # check: ok / MISSING, and how to fix it
  ./scripts/dev-setup.sh --packages     # only print the package install command
  ```
  [docs/DEVELOPER_SETUP.md](docs/DEVELOPER_SETUP.md) goes through each step:
  packages, formatter, hooks, git identity, the first build and the
  clang-tidy plugin the house rules need.

### Quick build

```sh
./scripts/local-build.sh            # configure + build + both test runs, into ./build
BUILD_DIR=build-rel ./scripts/local-build.sh -DCMAKE_BUILD_TYPE=Release
```

`scripts/local-build.sh` is a thin wrapper around:

```sh
cmake -G Ninja -B build -S . --toolchain cmake/toolchain-clang.cmake
cmake --build build
ctest --test-dir build -LE functional   # the unit tests
ctest --test-dir build -L functional    # the functional tests
```

Two kinds of test are kept apart. Unit tests test logic: they open no socket
and wait for nothing, so they pass or fail the same on any host. Functional
tests exercise real sockets and a real kernel, and build into
`statusbar_functional_test`. A build runs both, the unit tests first, and a
failure in either fails it; that is what `local-build.sh` does, and so CI.
The functional run has its own switch, for a host that cannot run them:

```sh
STATUSBAR_SKIP_FUNCTIONAL_TESTS=1 ./scripts/local-build.sh   # unit tests only
```

`./scripts/install-hooks.sh` installs a pre-commit hook for formatting and the house
rules (`./scripts/dev-setup.sh --install` runs it). `./scripts/install-hooks.sh --functional` adds the functional tests to it, for
the repository being committed to, when the staged change touches C++ or
CMake and that repository has a configured build directory. That step is off
unless asked for.

Each package's development package also installs them, as
`statusbar-<pkg>-functional-test`, to be run on a target.

### Sanitizers and coverage

The sanitizers are off by default and **mutually exclusive**: each changes
every object, so each has its own build directory, and configuring two at
once is a hard error. A test that trips one fails, with the stack of the
fault in its output.

| Sanitizer | Finds | One command | Build directory |
| --- | --- | --- | --- |
| AddressSanitizer | a read or write outside an object, a use after free, a leak (Linux) | `./scripts/local-build-asan.sh` | `build-asan` |
| UndefinedBehaviorSanitizer | signed overflow, a misaligned or null access, a shift out of range, an enum or bool with no valid value | `./scripts/local-build-ubsan.sh` | `build-ubsan` |
| ThreadSanitizer | a data race between two threads | `STATUSBAR_SANITIZER=tsan ./scripts/local-build.sh` | `build-tsan` |

The two wrappers are `local-build.sh` with `STATUSBAR_SANITIZER` set, so
every knob of `local-build.sh` applies: `STATUSBAR_TOOLCHAIN=gcc`,
`STATUSBAR_SKIP_FUNCTIONAL_TESTS=1`, `BUILD_DIR`, extra `-D` flags.
`ASAN_OPTIONS`, `UBSAN_OPTIONS` and `TSAN_OPTIONS` reach the tests.

On Linux from any host with a container engine, in the image the packages
are built in:

```sh
./scripts/container-sanitize.sh          # asan
./scripts/container-sanitize.sh ubsan
```

It runs the unit tests; `STATUSBAR_SKIP_FUNCTIONAL_TESTS=0` adds the
functional ones. The build tree and the compiler cache live in container
volumes, so a second run compiles only what changed. It builds for the host's
own architecture: the sanitizer runtimes do not work under user-mode
emulation.

In an IDE, or by hand, the `asan`, `ubsan` and `tsan` CMake presets are the
same builds:

```sh
cmake --preset asan && cmake --build --preset asan && ctest --preset asan
```

UBSan is built with `-fno-sanitize-recover`, so the first fault ends the
test.

Code coverage (LLVM source-based; needs `llvm-profdata` / `llvm-cov`):

```sh
cmake -G Ninja -B build-cov -S . --toolchain cmake/toolchain-clang.cmake -DENABLE_COVERAGE=ON
cmake --build build-cov && ctest --test-dir build-cov
cmake --build build-cov --target coverage-html   # also: coverage-collect, coverage-report
```

### Fuzzing (Linux)

Fuzzing uses Clang's built-in libFuzzer (`-fsanitize=fuzzer`). It defaults **ON
with Clang on Linux** and **OFF on macOS** (the macOS path builds the fuzzer
sources as plain executables). With it enabled, two aggregate targets
auto-discover every `*_fuzzer` binary in the build tree:

```sh
BUILD_DIR=build-fuzz ./scripts/local-build.sh -DENABLE_FUZZING=ON
cmake --build build-fuzz --target fuzz-smoke   # run each fuzzer once with a seed (quick check)
cmake --build build-fuzz --target fuzz-all     # campaign: ~30s per fuzzer, corpus under build-fuzz/fuzz/
```

Fuzzers are defined in `core`, `crypto`, `audio` and `avb`. For reproducible,
containerized campaigns (Debian + libc++), use the wrapper instead — see
[Debian packages](#debian-packages) below:

```sh
./scripts/container-fuzz.sh            # all fuzzers; FUZZ_DURATION=60 ./scripts/container-fuzz.sh avb to tune
```

### IDE setup

The repo ships a `CMakePresets.json`, so most IDEs configure with no manual
setup — just select a preset:

- **`default`** — aggregate build with the pinned clang/libc++ toolchain
  (`RelWithDebInfo`, `compile_commands.json` on). Use this for day-to-day work.
- **`dev`** — the same build under another name.
- **`gcc`**, **`gcc-dev`** — the same two with GCC and libstdc++.
- **`asan`**, **`ubsan`**, **`tsan`** — the sanitizer builds, each in its own
  directory.

Warnings are errors in every preset; `-DENABLE_WARNINGS_AS_ERRORS=OFF` turns that
off. Every preset has a `<name>-functional` test preset for the functional tests.

IDEs that read `CMakePresets.json` natively: **CLion** (2021.1+),
**Visual Studio** (2019 16.10+ / 2022), **VS Code** with the CMake Tools
extension, and **Qt Creator** (recent). From the command line:

```sh
cmake --preset default
cmake --build --preset default
ctest --preset default              # the unit tests
ctest --preset default-functional   # the functional tests
```

Without presets, point your IDE's CMake options at the toolchain file directly:
`--toolchain cmake/toolchain-clang.cmake`.

### Debian packages

Reproducible `.deb` builds for each library run in a Debian container (needs
`podman` or `docker`):

```sh
./scripts/container-build.sh             # build every package's .deb into deb-output/
./scripts/container-build.sh avb         # build avb and its dependencies only
./scripts/container-build-cross.sh       # cross-compile arm64 .debs (no qemu, no tests)
./scripts/container-fuzz.sh              # run the libFuzzer campaigns (core, crypto, audio, avb)
```

On a Debian- or Fedora/RHEL-based machine the same packages can be built
natively, for that machine, with no container at all. `scripts/local-build-debs.sh`
and `scripts/local-build-rpms.sh` (one script, `scripts/local-build-packages.sh`, with the
format fixed) walk the packages in dependency order, stage each one's install
under `build-debs/stage/` (or `build-rpms/stage/`) so the next package's
`find_package()` finds it, and write the packages to `deb-output-local/` or
`rpm-output-local/` (kept apart from the container builds, whose file names
are identical). They need no root to build; `--install-prereqs` runs the one
`apt-get install` / `dnf install` for the toolchain and development
libraries. A package that opts out of RPMs (`NO_RPM`, e.g. a private
DEB-only extension) is skipped by the rpm build.

```sh
./scripts/local-build-debs.sh --install-prereqs   # Debian: first time, install the prerequisites
./scripts/local-build-debs.sh                     # Debian: build every package's .deb natively
./scripts/local-build-rpms.sh                     # Fedora/RHEL: build every package's .rpm natively
./scripts/local-build-debs.sh avb                 # avb and its dependencies only
STATUSBAR_TOOLCHAIN=gcc ./scripts/local-build-debs.sh   # gcc/libstdc++ instead of clang/libc++
./scripts/local-build-tgz.sh                      # .tar.gz archives, no package tooling (macOS too)
```

### Raspberry Pi 5 image

`./scripts/build-pi5-image.sh` builds an SD-card image that boots a Raspberry Pi 5
into a working AVB node: Raspberry Pi OS Lite with the realtime kernel from
`rtkernel/`, `ptp4l` from `linuxptp4avb/`, the statusbar runtime packages
(atdecc-control's among them, so the web UI is served on port 80) and one AVB
entity chosen with `--entity`. It runs in a container and needs `podman`.
For example:

```sh
./scripts/build-pi5-image.sh                                  # a tone generator (the default)
./scripts/build-pi5-image.sh --entity audio-aaf --no-web-ui   # the Milan audio entity, for a conformance test
./scripts/build-pi5-image.sh --entity audio-tones-aaf --user admin --ssh-key ~/.ssh/id_ed25519.pub
                                                      # the Milan audio entity with tone controls, and a login
./scripts/build-pi5-image.sh --entity am824-aaf-bridge --mac-model   # the AM824 to AAF bridge, for a Mac
./scripts/build-pi5-image.sh --skip-build --debs /path/to/debs --entity audio-tones-aaf   # from packages already built
```

[pi5-image/README.md](pi5-image/README.md) has a command line for every kind
of image, the options, what the image does at first boot, and how to reach
it.

### Formatting

```sh
./scripts/reformat.sh                    # format all packages in place
./scripts/reformat.sh --check           # CI mode: non-zero exit if anything would change
```

## Documentation

- Each submodule's README opens with what it is, how to build it and where to
  read next; its `docs/` folder has a page per module or tool.
- [docs/HOWTO_NEW_AVB_ENTITY.md](docs/HOWTO_NEW_AVB_ENTITY.md) goes step by
  step from a JSON entity model to a running AVB entity.
- [docs/releases/](docs/releases/) has the release notes for every release,
  for the whole stack. They live only here.
- [docs/history/](docs/history/) keeps finished reports for the record.
