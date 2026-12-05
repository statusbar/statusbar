<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 2.12.0

Released 2026-11-16. What the release contains, what changed in the public
APIs and in behaviour, how it was built and verified, and where the
per-repository detail is.

2.12.0 is a fix-and-addition release over 2.11.0, the next day, from one
round of downstream review and a bench on an Intel E810. Two behaviours
change, both in avb under MAAP address mode: an entity holds its first
ENTITY_AVAILABLE until its MAAP block is defended, and it can keep its
defended range across a restart through a new option. Two latent faults in
core's durable file write are fixed. The embedded XDP program now has the
same identity in every build tree, and a changed program is swapped onto
the interface in one request. core gains a PTP hardware clock's pins and
periodic outputs, a client for the kernel's dpll family, descriptor ring
sizes, nudges for the link monitor, and a second layout for the launch-time
queue. Nothing on the wire changes. crypto, audio and atdecc-control carry
only the version bump.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `2.12.0`                      | `e4878e2` | `ccfe967` (2.11.0) |
| crypto           | `2.12.0`                      | `d4422ac` | `b228eb3` (2.11.0) |
| audio            | `2.12.0`                      | `42daac0` | `db8b039` (2.11.0) |
| avb              | `2.12.0`, `wireshark-v2.12.0` | `129efc3` | `7575332` (2.11.0) |
| atdecc-control   | `2.12.0`                      | `b18a325` | `6cdbc04` (2.11.0) |
| umbrella         | `2.12.0`                      | `c7c3013` | `145d6b1` (2.11.0) |

Every tag is annotated, on each repository's `main`, pushed by name to the
private origin and the three public mirrors (opensource, codeberg,
github), and verified against all of them.

## What changed

### core (2.11.0 to 2.12.0)

- `db40129` buffer: `write_file_durably()` resumes a write a signal
  interrupted instead of treating the short write as whole, and opens its
  temporary with `O_TRUNC` instead of `O_EXCL`, so a leftover from a crashed
  earlier life with the same pid is overwritten rather than refused for
  ever. Tests: a planted leftover; a 1 MiB write into a pipe under twenty
  signals. Also the tidy nit in `net_tc_launch_time.cpp`: the PTP queue is
  passed as a value the caller already unwrapped.
- `ed7449f`, `b78d3b3` net, cmake: the embedded XDP object is compiled with
  `-fdebug-compilation-dir=.` and its source and build directories mapped
  to fixed names, so the same source gives the same `XdpProgram::identity()`
  in every tree and an upgrade built elsewhere adopts the running program
  instead of resetting the adapter. A test refuses any build-tree path in
  the object. The object's bytes now reach the library through a source
  generated from the object at build time (`cmake/embed_file.cmake`)
  instead of a C23 `#embed`, because a compiler cache does not see an
  `#embed` input change and served stale bytes.
- `d9ce41d` net: `LaunchTimeQueue::rest_below` puts everything but the
  socket's timed traffic on the queues under the socket's queue, so the
  socket can take the top queue on a NIC whose scheduler weights every
  queue the same (ice). The classes stay in queue order, as a kernel
  before 6.4 insists.
- `ab681c4` net: `ring_params()` and `set_rx_ring()` (the RX ring alone,
  written only when it differs, since most drivers reset for it);
  `LinkMonitor::recheck()` and `told()` for a change no message reports;
  `rawnet_config_from()`, `mmap_config_from()`, `xdp_config_from()` public.
- `662ac0a` net: `phc::PhcDevice` (capabilities, pins, `PTP_PIN_SETFUNC2`,
  `PTP_PEROUT_REQUEST2` with a start or a phase, duty cycle, one shot),
  `phc::phc_index()`; `dpll::DpllClient` and `dpll::DpllWatch` (the
  kernel's DPLLs and their lock status, the monitor multicast group on the
  reactor; `CAP_NET_ADMIN`). Framing tested against hand-laid replies, a
  fuzzer for the parsers.
- `2ceb6ec` net: a changed XDP program takes the pinned one's place with
  `XDP_FLAGS_REPLACE` in one request instead of a detach and an attach,
  which igb and ice carry out without a reset; `XdpProgram::swapped()`.
  A failed open between the two takes the old program off, so nothing
  unnameable is left behind.

### avb (2.11.0 to 2.12.0)

- `4b296f7` avb_entity: under `--stream.address_mode=maap` the first
  ENTITY_AVAILABLE after a Link Up waits until the MAAP block is defended,
  so a Milan listener that discovers the talker never probes an address
  still being probed and never sits out TMR_RETRY for it.
- `c7b5bab` avtp, avb_entity: `MaapHandler::prepare(count, start)` probes a
  supplied start first; the acquirer saves the block it defends to the
  file named by the new `--stream.maap_range_file` and probes it first at
  the next start, so a restart keeps its destination addresses under the
  same StreamIDs and a bridge still holding the old registration does not
  refuse the new Talker Advertise (802.1Q-2018 35.2.2.8, Talker Failed 16).
  Empty, the default, keeps the fresh draw.
- `c2076be` avb_entity: a received frame is matched against the slot in hand,
  not looked up again by index inside the walk; the per-frame cost no
  longer grows with the square of the listener count.

### crypto, audio, atdecc-control (2.11.0 to 2.12.0, 1 commit each)

- Version bump only.

## Downstream: what a tree built on 2.11.0 must change

Nothing in the wire formats and no changed signature. Behaviour: under MAAP
address mode the first ENTITY_AVAILABLE is later by the probe time (about
a second) after a Link Up. The pinned XDP program's identity changes once
more with this build (the mapped object), so the first start of 2.12.0
replaces the 2.11.0 program - now in one request - and every later start
adopts. New on core: `net::phc::*`, `net::dpll::*`, `net::ring_params()`,
`net::set_rx_ring()`, `net::rx_ring_change()`, `LinkMonitor::recheck()` /
`told()`, `tc::LaunchTimeQueue::rest_below`, the three `*_config_from()`,
`XdpProgram::swapped()`. New on avb: `MaapHandler::prepare(count, start)`,
`MaapHandler::range_fits_pool()`, the range-file functions in
`avb_entity_maap.hpp`, `AvbEntityAudioIOConfig::stream_maap_range_file`
and `--stream.maap_range_file`.

## Build, test and verify

- Everything landed through the CI branch flow (`ci/<name>` built and
  tested on Linux arm64 by the cron, cherry-picked onto main, result tag
  per branch): three core fix branches, four core addition branches, three
  avb branches, then the five version bumps. One core branch failed its
  first run and was fixed before landing: the dpll family's requests need
  `CAP_NET_ADMIN`, which the x86 CI host's kernel enforced and the arm64
  node, without the family, had not shown. Every landed run passed.
- Before push, each branch was formatted with the pinned clang-format,
  gated by the block-statement plugin, scrubbed, built and tested on macOS
  arm64 against Homebrew LLVM 23.1.5, and built and tested natively on a
  Linux arm64 node (core 94 of 94, the XDP root group 6 of 6 on a veth, avb
  176 of 176).
- Suites at the tags (macOS counts): core 94, crypto 44, audio 22, avb
  176, atdecc-control 35.

## Where the detail is

- `core/docs/NET_MODULE.md`: the launch-time layout, the interface facts
  and ring sizes, the link monitor, the dpll family and the PTP clock's
  pins, and the XDP swap; `core/docs/BUFFER_MODULE.md`: the durable write.
- `avb/docs/TOOLS.md`: `--stream.address_mode=maap` and
  `--stream.maap_range_file`.
- `RELEASE_2_11_0.md`, `RELEASE_2_10_0.md`, `RELEASE_2_9_0.md`
  and earlier (this folder): the previous releases.
