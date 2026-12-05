<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 2.15.0

Released 2026-11-20. What the release contains, what changed in the public
APIs and in behaviour, how it was built and verified, and where the
per-repository detail is.

2.15.0 follows 2.14.0 by a day and carries one piece of work: the dpll
client in core reads and sets pins. A device's lock status was all the
client had; on a NIC like the E810 the SMA and U.FL connectors, the
ports' recovered clocks and the internal oscillator are dpll pins, and a
word clock out of an SMA is a pin set to a frequency and connected as an
output of the PPS device. `DpllClient` now dumps and reads pins, sets a
pin's frequency, phase adjustment, and its state, priority or direction on
one device, and `DpllWatch` hands the pin notifications to a callback.
Nothing on the wire changes. crypto, audio, avb and atdecc-control carry
only the version bump. The version is minor for the new API.

Every tag is annotated, on the commit each repository's `main` had when
the version bump landed, pushed by name to the private origin and the
three public mirrors (opensource, codeberg, github), and verified against
all of them.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `2.15.0`                      | `639a9bf` | `372d8b6` (2.14.0) |
| crypto           | `2.15.0`                      | `35fcafa` | `bd0300f` (2.14.0) |
| audio            | `2.15.0`                      | `2bd434c` | `823b5a8` (2.14.0) |
| avb              | `2.15.0`, `wireshark-v2.15.0` | `743ea80` | `84e9f0a` (2.14.0) |
| atdecc-control   | `2.15.0`                      | `d67f43a` | `2c11219` (2.14.0) |
| umbrella         | `2.15.0`                      | `620d9c1` | `d150a65` (2.14.0) |

## What changed

### core (2.14.0 to 2.15.0)

- `f675107` net: the dpll client reads and sets pins. `DPLL_CMD_PIN_GET`
  as a dump (`pins()`) and for one pin (`pin(id)`), each a `dpll::Pin`
  with its id, clock id, module name, the three labels (the E810's "SMA1",
  "U.FL2"), type, capability flags, frequency and the ranges it may take
  (`frequencies_supported`, `supports_frequency(hz)`), the
  phase-adjustment range, granularity and value, the media's fractional
  frequency offset, and how each device it is wired to sees it
  (`on_devices`: direction, state, priority, phase offset, frequency
  offset) or, behind a mux, how each mux pin does (`on_pins`). The phase
  offset is in femtoseconds, the kernel's picoseconds times
  `DPLL_PHASE_OFFSET_DIVIDER`. `DPLL_CMD_PIN_SET` as
  `set_pin(id, PinChange)`: a frequency and a phase adjustment belong to
  the pin and go at the top level; a state, a priority or a direction
  belong to the pin on one device and go in a parent-device nest, as the
  kernel takes them, so `PinOnDeviceChange` names the device.
  `set_frequency()`, `set_phase_adjust()`, `set_state()`, `set_priority()`
  and `set_direction()` each ask for one thing. `DpllWatch::on_pin()`
  takes a callback for the pin create, change and delete notifications,
  which the watch passed over before and still does when none is set. The
  device event enum is now `Event`, with `DeviceEvent` kept as an alias.
  The client's reply buffer grows to 16 KiB for a pin dump. The framing is
  checked against `linux/dpll.h` where the headers have it; `parse_pin`
  is under the fuzzer with `parse_device`.

### crypto, audio, avb, atdecc-control

Version bump only.

## Downstream: what a tree built on 2.14.0 must change

Nothing in the wire formats and no changed signature. `DeviceEvent` still
names the dpll watch's event enum through an alias. New on core:
`dpll::Pin`, `PinOnDevice`, `PinOnPin`, `PinChange`, `PinOnDeviceChange`,
`PinOnPinChange`, `FrequencyRange`, `PinType`, `PinDirection`, `PinState`
and their name functions; `DpllClient::pins()`, `pin()`, `set_pin()`,
`set_frequency()`, `set_phase_adjust()`, `set_state()`, `set_priority()`,
`set_direction()`; `DpllWatch::on_pin()`; the `build_pin_*` and
`parse_pin` framing functions.

## Build, test and verify

- Everything landed through the CI branch flow (`ci/<name>` built and
  tested on Linux by the cron, cherry-picked onto main, result tag per
  branch): one core branch, then the five version bumps.
- Before push, the branch was formatted with the pinned clang-format,
  gated by the block-statement plugin, scrubbed, built and tested on macOS
  arm64 against Homebrew LLVM 23.1.5, and built and tested natively on a
  Linux arm64 node (core 94 of 94; the `linux/dpll.h` static checks
  compile there).
- The live pin test lists the kernel's pins, reads each back and asks each
  for the frequency it already has. No machine in this tree or in CI has a
  kernel registering a dpll device, so it has only ever skipped; the
  framing is tested against hand-laid E810 replies instead. The first run
  against real hardware is downstream.
- Suites at the tags (macOS counts): core 94, crypto 44, audio 22,
  avb 176, atdecc-control 35.

## Where the detail is

- `core/docs/NET_MODULE.md`: the dpll family, its devices and pins.
- `RELEASE_2_14_0.md`, `RELEASE_2_13_0.md` and earlier (this
  folder): the previous releases.
