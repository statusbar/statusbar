<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 2.10.0

Released 2026-11-15. What the release contains, what changed on the wire
and in the public APIs, how it was built and verified, and where the
per-repository detail is.

2.10.0 is a conformance and correctness release over 2.9.0, one day on.
Seven findings from a reviewer's rebase onto 2.9.0 are fixed, each with a
test that failed before: three in core (the netdev UAPI checks that never
compiled, an AF_XDP socket left zero-copy under a generic program, and a
`MappedFile::advise(dont_need)` that did nothing on Linux), three in avb
(a MAAP acquisition that put every talker back on VLAN 2, an adopted Class
A Domain taken without validation, and a controller's
DEREGISTER_UNSOLICITED_NOTIFICATION fanned out under Milan where each copy
reads as the recipient's own) and one in audio (a BW64 fuzzer that only
looked at sizes). A MAAP start probed five times for four, because the
kit saw the start-up Link Up twice; it now sees it once. crypto and
atdecc-control carry only the version bump.

Things that change what goes on the wire: a MAAP block keeps each talker
stream on its VLAN, configured or adopted, in the Talker Advertise,
CONNECT_TX_RESPONSE and GET_STREAM_INFO; a Class A Domain with VID 0, VID
4095 or a priority above 7 is not adopted; under the milan13 profile a
controller's DEREGISTER produces no unsolicited copy to anyone; a start
sends four MAAP PROBEs. Under the classic profile the DEREGISTER fan-out of
IEEE 1722.1-2021 7.5.2 stands.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `2.10.0`                      | `bdc8595` | `7d833e2` (2.9.0) |
| crypto           | `2.10.0`                      | `40243c9` | `5ecc449` (2.9.0) |
| audio            | `2.10.0`                      | `435582c` | `0a64cef` (2.9.0) |
| avb              | `2.10.0`, `wireshark-v2.10.0` | `c101b6b` | `8d6ef55` (2.9.0) |
| atdecc-control   | `2.10.0`                      | `2352d58` | `8a829ab` (2.9.0) |
| umbrella         | `2.10.0`                      | `fb34f16` | `75769d9` (2.9.0) |

crypto and atdecc-control carry only the version bump. The mains and the
tags are on the staging remote and on all three public mirrors
(opensource, Codeberg, GitHub), verified ref-for-ref after the push.

## What changed

Each item names the clause where one applies and the commit on main.
Every commit carries the test that pins it.

### core (2.9.0 to 2.10.0, 5 commits including the version bump)

- **The netdev UAPI checks are gated by configure-time probes**
  (`f86a71e`). `linux/netdev.h` spells its attributes and flags as
  enumerators, so `#if defined(NETDEV_A_DEV_MAX)` and
  `#if defined(NETDEV_XSK_FLAGS_TX_LAUNCH_TIME_FIFO)` were false on every
  header and the static_asserts behind them never compiled (the mirrored
  values were right by hand). `HAVE_NETDEV_XSK_FEATURES` (Linux 6.8) and
  `HAVE_NETDEV_XSK_LAUNCH_TIME` (6.15) are now `check_cxx_source_compiles`
  probes in `net/CMakeLists.txt`, the asserts sit behind them, and a test
  repeats the comparison at run time under the same macros.
- **An AF_XDP socket is bound after the program is attached, copy under a
  generic attach** (`98d76c0`; `net_linux_xdp.hpp`). `XdpContext::open()`
  bound before attaching, so under `XdpBindMode::auto_` the kernel took
  zero-copy and a native attach that fell back to generic, or an adopted
  generic pin, left a zero-copy socket under a generic program, which no
  driver path serves (igb refuses every TX kick with EINVAL). The program
  is now attached or adopted first; `detail::bind_flags_for(bind,
  attached)` gives `auto_` the kernel's choice only under a native program
  and `XDP_COPY` under a generic one. `BpfState::attach(if_index, plan)`
  attaches alone; `register_xsk()` registers the bound socket for a fresh
  and an adopted program alike.
- **The attach precedes the bind only where the bind needs it**
  (`bdc8595`). Attaching first made a bind that then failed cost an
  attach and a detach, each an adapter reset on some drivers (igb), and the
  refused zero-copy bind is the one a caller retries in copy mode. The bind
  flags depend on the attach result only under `auto_`, so
  `detail::attach_precedes_bind(bind)` says only `auto_` attaches first;
  under `copy` or `zero_copy` the bind goes first and the attach after, as
  before 2.10.0.
- **`MappedFile::advise(dont_need)` drops the pages on Linux**
  (`16e0515`; `mem_mapped_file.cpp`, `MEM_MODULE.md`). glibc and musl answer
  `POSIX_MADV_DONTNEED` with 0 and no system call; `advise()` now calls
  `madvise(2)` on Linux with the `MADV_*` flags and reports errno, and keeps
  `posix_madvise` elsewhere. `dont_need` on a range still under
  `lock_range()` is refused (EINVAL): unlock first. Pinned through
  `/proc/self/pagemap`.

### crypto (2.9.0 to 2.10.0, 1 commit)

- Version bump only.

### audio (2.9.0 to 2.10.0, 2 commits including the version bump)

- **The BW64 fuzzer checks what it gets back** (`8a112c8`;
  `audio_bw64_reader_fuzzer.cpp`). Every view `parse_bw64()` returns must
  lie inside the input, the data span must start at `data_offset` and fit
  `data_size`, and `frames * block_align` must fit the data present; a
  violation traps, so the offset and length arithmetic is under the fuzzer
  as well as the crashes.

### avb (2.9.0 to 2.10.0, 6 commits including the version bump)

MAAP, IEEE 1722-2025 Annex B:

- **A MAAP block keeps each stream on its VLAN** (`fe847f9`;
  `avb_entity_maap.hpp`). Publishing an acquired block wrote each stream's
  dest MAC with `configure_stream()` and no VLAN, so the VLAN fell back to
  the Class A default every acquisition, which since 2.9.0 is every Link
  Up: ACMP's picture of the stream named VLAN 2 while the frames stayed on
  the configured or adopted VLAN. The static
  `MaapAddressAcquirer::publish_block()` now passes the stream's own
  `stream_vlan_id` through.
- **A Link Up while the link is already up does not reach MAAP**
  (`dc123d2`; `avb_entity_kit.hpp`). The runner raises the start-up Link Up
  itself and then installs a `LinkMonitor` that reports the first state it
  sees, so the kit raised PortOperational! (B.3.5.9) twice within
  milliseconds and the second restarted the probe sequence: five PROBEs
  per start. The kit keeps a link-up state (`link_up()`), set by Link Up,
  cleared by Link Down and by `stop()`, and tells MAAP only on the first.
  The supervisor, whose table has no row for a repeated Link Up, is
  forwarded every one as before.

SRP and ATDECC:

- **A Class A Domain with a reserved VID or an impossible priority is not
  adopted** (`5e2abe7`; `nanoavb_srp.hpp`; IEEE 802.1Q-2022 Tables 9-2,
  9-3). `on_remote_domain()` adopted VID 0, VID 4095 and any priority the
  octet could hold. `MsrpHandler::adoptable()` now requires VID 1 to 4094
  and priority 0 to 7; anything else is left alone and the Domain in force
  kept. (`760d576` removes six lines of another handler's comment
  that sat above `adoptable()`.)
- **A controller's DEREGISTER_UNSOLICITED_NOTIFICATION is told to nobody
  under Milan** (`f1f6377`; `nanoavb_entity.cpp`; Milan v1.3 5.4.5.1, Table
  5.20). 1722.1-2021 7.5.2 lists the command, and the entity fanned a
  successful one out under both profiles. Milan addresses every copy with
  the recipient's own `controller_entity_id`, so controller B received a
  successful DEREGISTER of its own and a controller built on la_avdecc
  dropped its subscription while the entity still held it. Under
  `milan13` nobody is told; the automatic deregistration of Table 5.20
  still reaches the controller removed; `classic` keeps the 7.5.2 fan-out.

### atdecc-control (2.9.0 to 2.10.0, 1 commit)

- Version bump only.

## Downstream: what a tree built on 2.9.0 must change

No new wire format. API changes:

- core, changed: `detail::BpfState::attach(if_index, plan)` no longer
  takes the queue and socket; call `register_xsk(queue_id, xsk_fd)` after
  the bind. Added: `detail::bind_flags_for(XdpBindMode, XdpAttachMode)`;
  the `HAVE_NETDEV_XSK_FEATURES` and `HAVE_NETDEV_XSK_LAUNCH_TIME`
  definitions on `statusbar::net`.
- core, behaviour: `MappedFile::advise(dont_need)` drops pages on Linux and
  refuses a range still locked by `lock_range()` with EINVAL; under
  `XdpBindMode::auto_` the program is attached before the bind and a
  generic attach binds copy; under an explicit mode the bind still comes
  first.
- avb, changed: `MaapAddressAcquirer::publish_block()` is public and
  static; `AvbEntityKit::link_up()` is new; `MsrpHandler::adoptable()` is
  new.
- avb, behaviour: MAAP keeps the stream VLAN; a Domain with VID 0, 4095 or
  priority above 7 is not adopted; `milan13` sends no copy of a
  controller's DEREGISTER; a start sends four PROBEs.

## Not changed

- **The classic DEREGISTER fan-out.** IEEE 1722.1-2021 7.5.2 lists the
  command, so under `classic` the remaining controllers are notified as
  before, with the same per-recipient addressing. A controller that reads
  such a copy as its own deregistration is reading 1722.1 the Milan way.
- **The runner's two Link Ups.** The synchronous start-up Link Up and the
  monitor's first report both still happen; the kit absorbs the repeat.
- **AM824 SYT** and the ~60 low findings carried from 2.7.0.

## Build, test and verify

- Each change landed through the CI branch flow (`ci/<name>` built and
  tested on Linux arm64 by the cron, cherry-picked onto main, result tag
  per branch): two core branches, one audio branch and four avb branches
  since 2.9.0, and the five version bumps. Every run passed.
- Before push, each branch was formatted with the pinned clang-format,
  gated by the block-statement plugin, scrubbed, and built and tested on
  macOS arm64 against Homebrew LLVM 23.1.5. The core branch was also built
  natively on a Linux arm64 node and its mapped-file, netdev and XDP
  groups run as root; both netdev probes fired on 6.18 headers, the
  pagemap test counted four pages dropping to none, and an AF_XDP open on
  a driver without native XDP attached generic and bound copy.
- Suites at the tags (macOS counts): core 90, crypto 44,
  audio 22, avb 176, atdecc-control 35.

## Where the detail is

- `core/docs/NET_MODULE.md`: the attach-before-bind rule;
  `core/docs/MEM_MODULE.md`: `advise()` on Linux.
- `avb/docs/ENTITY_CONSTRUCTION_KIT.md`: the profile table rows for
  Domain adoption and the DEREGISTER fan-out.
- `RELEASE_2_9_0.md`, `RELEASE_2_8_0.md`, `RELEASE_2_7_0.md`,
  `RELEASE_2_5_0.md` and `RELEASE_2_4_0.md` (this folder): the
  previous releases.
