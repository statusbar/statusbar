<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 3.2.0

Released 2026-12-05. What the release contains, what changed on the wire and
in the defaults, how it was built and verified, and where the detail is.

3.2.0 is a minor release. It adds an AM824 <-> AAF bridge entity, AM824
media clock recovery, a Raspberry Pi 5 SD-card image, a minimal AVB
entity on Zephyr, a build option that compiles logging out, and launch
time counters in core. It fixes several IEEE 1722.1 listener answers and
how an entity behaves across a link drop and a grandmaster loss. Every
repository's documentation was audited and rewritten where it was wrong.
A few public pieces that were never driven, or always read false, are
removed; they are listed under Public API changes.

Things that change what goes on the wire, or what a default does:

- **A Link Up restarts SRP.** MSRP and MVRP forget the registrations they
  held and declare again at once, so the reservations come back without
  waiting for the peers' LeaveAll.
- **A link drop sends no ENTITY_DEPARTING** and keeps `available_index`;
  the entity's ADP picks up where it left off when the link returns. A
  stop after a link drop still sends ENTITY_DEPARTING.
- **The grandmaster an entity reports** (GET_AVB_INFO, ADP) is the one
  the host's ptp4l follows, when the entity follows ptp4l.
- **IEEE 1722.1 listener:**
  - fast-connect retries take each remembered talker in turn, so an
    absent talker holds up no other;
  - a fast connect sends no FAST_CONNECT flag (1722.1-2021 Table 8-4);
  - a sink freed by a refused or timed-out DISCONNECT_RX withdraws its
    MSRP declaration and leaves its group;
  - CONNECT_RX_RESPONSE carries the talker's stream ID, address, VLAN,
    count and flags, on success or refusal, and GET_RX_STATE reports the
    flags;
  - a CONNECT_RX for the talker a sink is already on asks the talker;
  - the listener's bindings are saved across a restart by default.
- **A lost grandmaster stops nothing.** Streams and SRP stay up through a
  grandmaster loss in every profile (Milan v1.3 Annex B.1: media clocks
  hold over at least 5 s); the talker sets `tu`. The supervisor now
  reaches its `Degraded` state on the loss and logs it, and returns to
  `Ready` when a grandmaster is in force again.
- **Library diagnostics go through the logger**, all on stderr,
  unbuffered. A few lines too long for one log payload are now several.
- **Entity services order after `network.target`**, as `gptp.service`
  does.
- **A MessagePipe holds its full capacity N** (it held N - 1).

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `3.2.0`                       | `dfb91c1` | `505505c` (3.1.0) |
| crypto           | `3.2.0`                       | `9bde7f6` | `f68fd8c` (3.1.0) |
| audio            | `3.2.0`                       | `c4620a5` | `91c4e87` (3.1.0) |
| avb              | `3.2.0`, `wireshark-v3.2.0`   | `55ec85f` | `9fb68b7` (3.1.0) |
| atdecc-control   | `3.2.0`                       | `5cb66f9` | `4ea95cb` (3.1.0) |
| umbrella         | `3.2.0`                       | `84a2ad3` | `c4f4dc0` (3.1.0) |

The mains and the tags are on the staging remote and on all three public
mirrors (opensource, Codeberg, GitHub), verified ref-for-ref after the
push.

## What changed

Each item names commits on main. Every commit carries the tests that pin
it.

### core (3.1.0 to 3.2.0, 19 commits including the version bump)

- **Launch time** (`b9b192e`, `0ccf450`, `719870f`). `LaunchOrder`
  withdraws a frame its talker's ring refused; `XdpSocketStats` counts
  the kicks the kernel accepted; `LaunchKickCheck` counts the frames
  kicked after their launch time.
- **Platform choices** (`2ee4004`, `0250d24`). CMake options named for
  what they choose pick each platform-dependent source:
  `STATUSBAR_REALTIME_CLOCK`, `STATUSBAR_STOP_TOKEN`, `STATUSBAR_RAWNET`,
  `STATUSBAR_CRITICAL_SECTION` and `STATUSBAR_ATOMIC64`, with Zephyr
  choices for each. The portable choices build and pass the unit tests on
  Linux too.
- **`STATUSBAR_LOGGING`** (`174ebe7`). ON by default; OFF compiles the
  libraries' log calls away and links no formatting code, while format
  strings are still checked at compile time.
- **MessagePipe** (`914bedf`): Fifo and Timestamped pipes hold their
  full capacity N.
- **Builds** against Ubuntu 24.04's Linux 6.8 headers (`37d1942`); the
  Debian images take Linux UAPI headers from trixie-backports
  (`537681a`).
- **Docs**: new logging and fmt pages, a launch time section, the block
  gate, the newer primitives; the HTTP page renamed; finished plans moved
  to `docs/history/`.

### crypto (3.1.0 to 3.2.0, 5 commits including the version bump)

- The Debian images take UAPI headers from trixie-backports (`6cd1802`).
- **Docs**: the software AES is described as the constant-time bitsliced
  code it is; the Raspberry Pi 5 has the ARMv8 crypto extensions; the
  README says nothing here is post-quantum.

### audio (3.1.0 to 3.2.0, 13 commits including the version bump)

- **Fuzzing**: a standalone build registers `fuzz-smoke` and `fuzz-all`
  (`addc4c2`).
- **`statusbar-ltc-gen`**: `--quiet` silences everything but errors, and
  `--output=/dev/stdout` works (`3e20674`); the help names
  `--config-load` and `--config-save` (`ed53610`).
- **LTC playback runs in the library** (`538d4f1`): `ltc_player`'s
  `play_with_fixed_timecode()` and `play_with_realtime_clock()` play on
  any `audio::OutputStream`, told the time, with unit tests on synthetic
  time and a functional test.
- **The playback monitor reads only what the audio thread publishes**
  (`6301d96`); the counters were plain fields read across threads.
- **`MockOutputStream` step mode** (`00fd7db`): with
  `MockConfig::manual_steps`, `step(n)` runs periods on the caller's
  thread.

### avb (3.1.0 to 3.2.0, 50 commits including the version bump)

- **AM824 <-> AAF bridge** (`324a66e8`, `5f9477b3`, `f0ff6e66`,
  `86eb1704`, `12cae940`, `cbedb774`): `statusbar-avb-am824-aaf-bridge`
  carries an AM824 input out as AAF and back, with a Milan model and a
  Mac-compatible one.
- **AM824 media clock recovery** (`fa2264fa`, `541ff9b1`): an AM824
  input as the media clock's source, recovered from its timestamps; a
  host can claim an AM824 input's timestamps before `start()`
  (`f19c5bc3`).
- **Entity selection** (`54e91718`): `statusbar-avb-entity list` and
  `set <kind>` choose the entity a node runs.
- **SRP and ADP across a link drop** (`e959fcae`, `30b9ea49`, `ec812a30`).
- **gPTP**: the reported grandmaster is the one ptp4l follows
  (`ef333205`, `dc90e4fd`); a lost grandmaster's log line names why
  (`f6941023`); `ptp.spin_yield_interval_ns` sets the spin's yield
  (`f559d5ac`).
- **IEEE 1722.1 listener** (`a152e924`, `79bf68b9`, `ec79e8ae`,
  `d43922e8`, `516ebe99`, `b0edb3e3`, `d7b3764b`); the ctl tool reports
  the listener's answer (`b0efcd08`); the counters tool takes only its
  own answers (`29c34836`).
- **Logging** (`05a6d79d`, `2672bc8a`, `a6bf7486`): library diagnostics
  through the logger.
- **nanoavb** (`de1c2fb1`, `c6fb0668`, `19bac61a`): Degraded on a
  grandmaster loss, stopping nothing; MVRP status as what this end
  declares and what the bridge declares; three unused state machines
  removed.
- **Packaging**: entity units order after `network.target` (`f88a63ff`);
  a package build replaces every package it made (`14354bed`).
- **owlm**: the help names the analyzer that ships (`a1aaf3d0`).
- **Docs**: the entity kit page starts current and covers the bridge and
  AM824 clock recovery; the listener's answers; one nanoavb architecture
  page written from the code; tool and timing pages fixed.

### atdecc-control (3.1.0 to 3.2.0, 7 commits including the version bump)

- **Widget bridge**: stream connections as a matrix and as a list
  (`5e9fdfe`); it serves every IPv6 and IPv4 address (`e6cc94a`).
- **Docs**: a design page written from the code; operations with the
  systemd unit; every option of the bridge.

### umbrella

- **Raspberry Pi 5 SD-card image** (`470fb8a` and the commits after it):
  `build-pi5-image.sh` builds an image with the realtime kernel on its own
  device trees, linuxptp4avb, the runtime packages and one AVB entity.
  The card names itself, takes any address (DHCP, link-local), serves the
  web UI on port 80 over IPv4 and IPv6, and shows its name and addresses
  on the console.
- **`pi5-image/boot-test.sh`** (`922d5bb`) boots a finished image in
  systemd-nspawn and checks its first boot.
- **Release notes** live only here, in `docs/releases/` (`f2120ce`).
- **`container-fuzz.sh`** fuzzes audio, and works for every package past
  core (`735fb88`).
- The unused post-receive CI hook is removed (`90d4638`); a commit-msg
  hook runs the private commit check where one is installed (`6cc6515`).
- zephyr bumped to a minimal nanoavb entity (`e48cd0a`, `3af48d9`);
  linuxptp4avb to 0.4.3 (`e4814a9`).

## Public API changes

- **Removed:** `nanoavb_msrp_listener_sm.hpp`,
  `nanoavb_talker_engine_sm.hpp` and `nanoavb_listener_engine_sm.hpp`
  (never driven: the kit's per-stream code does that work);
  `AvbEntityHost::mvrp_joined()` (it always read false).
- **Renamed:** the supervisor callback `degrade_stop_streams` is
  `report_degraded`; new `report_relocked`; `enter_ready` is the
  Init -> Ready action, no longer the `Ready` entry hook.
- **Added:** `MvrpHandler::declares_vlan()` and `peer_declares_vlan()`,
  `AvbEntityHost::mvrp_declares()`, `mvrp_peer_declares()` and
  `streams_up()`; `AvbEntityKit::current_vlan_id()` is public;
  `ltc_player.hpp`; `MockConfig::manual_steps` and
  `MockOutputStream::step()`; core's platform choice options and
  `STATUSBAR_LOGGING`.
- **Changed:** the LTC playback states' counters are atomics
  (`frames_generated`, `total_samples_generated`, `short_periods`):
  read them with `load()`. A MessagePipe of capacity N holds N entries.
  The entities' status lines print
  `mvrp[vlan=<vid> declared=yes|no registered=yes|no]`.

## Not changed, and known open

- A talker declares an accumulated latency of 0 in its Talker Advertise.
- No credit-based shaper: a software cbs does not shape the stream
  talker, whose socket bypasses the qdisc layer.
- Saved values do not record the model they were saved under.

## Packages beside the release

Not tagged 3.2.0, as they keep their own versions:

- **linuxptp4avb 0.4.3**: `gptp.service` orders after `network.target`.
- **rtkernel**: unchanged since 3.1.0 apart from its docs; the image
  builds `6.12.90-nohzfull-rt+` by default.
- **zephyr**: the example apps, including the nanoavb entity (295,752 B
  of flash on a NUCLEO-H753ZI with logging compiled out).

## Build, test and verify

- Every change landed through the CI branch flow: each run builds and
  tests all five packages on Linux x86-64 (with an AddressSanitizer
  stage) and arm64, unit and functional tests. A commit check refuses a
  commit with the wrong author, a trailer, a long line or a term kept out
  of public text.
- Before push, each branch was formatted with the pinned clang-format,
  gated by the block-statement plugin in strict mode, and built and
  tested on macOS arm64; new functional tests ran 300 times in a row.
- The Raspberry Pi 5 image was boot-tested in systemd-nspawn before it
  went on a card, and runs on a bridge node beside two other AVB nodes.
- The Zephyr example apps were all built for a NUCLEO-H753ZI.

## Where the detail is

- `avb/docs/ENTITY_CONSTRUCTION_KIT.md`: the bridge, AM824 clock
  recovery, a host's own consumer.
- `avb/docs/ACMP_STATE_MACHINES.md`: the listener's answers.
- `avb/docs/NANOAVB_ARCHITECTURE.md`: the supervisor and Degraded.
- `core/docs/LOGGING_MODULE.md`, `core/docs/PLATFORM_CHOICES.md`,
  `core/docs/NET_MODULE.md` (launch time).
- `audio/docs/LTC_MODULE.md`: the playback runs.
- `pi5-image/README.md`: the image and its boot test.
- `RELEASE_3_1_0.md` and the earlier notes (this folder): the previous
  releases.
