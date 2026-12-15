<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.1.0

Released 2026-12-15. What the release contains, what changed on the wire
and in the defaults, what a tree built on 4.0.0 must change, how it was
built and tested, and where the detail is.

4.1.0 makes the entity kit fit a microcontroller. The same code that
runs on a Raspberry Pi now runs as an AVB device on a NUCLEO-H753ZI, a
Cortex-M7 board: an 8 channel AAF stream and a CRF stream each way at
48 kHz, in 525 KB of flash and 294 KB of main RAM, with the processor
75 % busy.

- **An entity takes the memory its model needs.** Its tables were sized
  for the largest model anybody might load. The audio entity with the
  tones model held 1.36 MB on a 64-bit host and holds 0.52 MB now.
- **A new entity kind, `tones`**, for a device with no audio of its own.
  It answers as `audio-tones-aaf` does, and adds the audio its AAF
  inputs receive to its eight tones.
- **48 kHz.** The tones entity runs at the rate its model gives, and two
  48 kHz models ship.
- **What differs between platforms is a build option**, so a port to a
  device without sockets, files or an operating system's clocks picks
  its sources and edits none.

On Linux an entity that ran 4.0.0 needs no change to its configuration.
A tree that builds on the libraries may: see Public API changes.

Things that change what goes on the wire, or what a default does:

- **The tones are more exact.** The oscillator runs in double precision.
  A tone was up to 0.35 Hz off at 20 Hz and 0.007 Hz off at 1 kHz, at
  96 kHz. It now keeps its frequency to under a billionth of a hertz,
  and its level no longer wanders.
- **An entity has room for what its model declares, and no more.** A
  change the model leaves no room for is refused, as a full table
  refused one before.
- **The audio entity refuses a model whose audio streams are not at
  96 kHz**, the one rate it runs. It ran any such model at 96 kHz
  whatever the model said.
- **`json2bin` refuses a model with `entity.model_id`.** The value went
  into the compiled model and no entity read it. An entity's model ID is
  set in its configuration: `[entity] model_id`, or
  `--entity.model_id`. A model ID in an AEMXML file or a compiled model
  reads back as 0 once it has been through JSON.
- **`aemxml_tool.py validate` exits 2 when lxml is not installed**, with
  one line that says how to get it. It ended in a traceback.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `4.1.0`                       | `0642007` | `a172ffa` (4.0.0) |
| crypto           | `4.1.0`                       | `44dd70b` | `a418a43` (4.0.0) |
| audio            | `4.1.0`                       | `978583a` | `7177c90` (4.0.0) |
| avb              | `4.1.0`, `wireshark-v4.1.0`   | `43ab17c` | `f9dd0b2` (4.0.0) |
| atdecc-control   | `4.1.0`                       | `0b26265` | `8e47bd3` (4.0.0) |
| umbrella         | `4.1.0`                       | its tag   | `6c82f50` (4.0.0) |

The umbrella's commit is the one its tag `4.1.0` names: these notes are
in it and cannot give its hash.

## What changed

Each item names commits on main.

### core (4.0.0 to 4.1.0, 24 commits including the version bump)

- **More platform choices** (`9066aeb`, `0d99b18`, `1c03c56`,
  `6cf6637`). Each is a CMake variable that picks a source or a header,
  and the default is what 4.0.0 built:
  - `STATUSBAR_ETHERNET_PORTS`: `sockets`, or `driver`, where a port
    hands each frame to the code that drives the MAC
    (`net::EthernetDriverPort`);
  - `STATUSBAR_RAWNET` takes `owner`: control frames come from and go to
    that code through `net::owned_interface()`, with no network stack;
  - `STATUSBAR_INTERFACE_ADDRESS`: `posix`, `zephyr` or `owner`;
  - `STATUSBAR_COUNTER_BITS`: 64, or 32 where a 64-bit atomic costs a
    lock;
  - `STATUSBAR_ALLOCATION_COUNT`: `replace`, or `none`, which leaves the
    global `operator new` alone. An AddressSanitizer build takes `none`
    by itself, so its tests run on the sanitizer's own pair.
- **`mem::Pools`** (`bc84cdd`, `625d73e`): lock-free pools of memory
  blocks in size classes, usable from any thread and as a
  `std::pmr::memory_resource`. A block is a `PoolBlock`, passed by
  value. It has one owner, gives itself back, and no call gives up its
  pointer.
- **`itc::MessagePipe`** (`26fb91b`, `e484329`). A FIFO's message can be
  written and read in its slot: `claim()`, `commit()`, `front()` and
  `pop()`. A FIFO also takes a message that owns something and cannot
  be copied, such as a `PoolBlock`.
- **`realtime::RateReference`** (`925c884`) measures a counter's rate
  against a reference crystal's.
- **`itc::Published`** (`55c6aac`) holds a 64-bit value on a processor
  without 64-bit atomics.
- **Names from `sm` are smaller** (`9576788`). The name of an enum
  value, type or function kept the compiler's whole signature in the
  program, about 180 bytes for a name of 20. The names are the same.
- **A reactor's poll cycle allocates nothing** once its ports are added
  (`9345fb8`).
- **The block gate** (`2307bcc`) says `OTHER PLATFORM` for a source the
  build did not pick. A strict run counted it as a file it failed to
  check.

### crypto (4.0.0 to 4.1.0, 1 commit)

The version bump.

### audio (4.0.0 to 4.1.0, 3 commits including the version bump)

- **The presentation queue** takes all its memory from the resource it
  is given (`3a1c15e`), and reads and writes a frame with no 64-bit
  division and no 64-bit atomic (`bafd2b6`).

### avb (4.0.0 to 4.1.0, 54 commits including the version bump)

- **Memory from the model** (`90574ef5`, `437f1dd0`, `e4be8d18`,
  `17ac7300`, `54fe9002`, `5539c752`, `5012d8c4`, `7ea9f2b5`,
  `2dbe0efe`, `8143e0e0`). The descriptor handler, the listener's
  inputs, the dynamic audio maps and the stream frames take their room
  once, when the entity is made, from the memory resource it is given.
  The model can be a view of bytes in flash.
  `STATUSBAR_MAX_AVB_INTERFACES`, 2 by default, can be 1 for a device
  with one network port.
- **A memory map** (`59325f21`, `838a1663`, `46f0d573`, `b8d7d7aa`).
  `statusbar-avb-memory-map` makes an entity from a model and names each
  part it holds and what decides its size. Tests hold the tones and
  audio entities to a budget for each part. See `docs/MEMORY_BUDGET.md`.
- **The tones entity** (`48b9849b`, `5d78dc55`, `29b4225f`, `5e32de41`,
  `cde1aea1`). `AvbEntityTones`, the program `statusbar-avb-tones` and
  the `tones` kind of `statusbar-avb-entity`. A test gives it and the
  audio entity one configuration and compares what each sends and
  answers, octet for octet.
- **The input mix** (`27786b82`, `4eb846db`, `2ee35eb8`, `0f44bbb5`).
  Input channel 1 is added to output channel 1 and so on, each input at
  half level (-6.02 dB), 1 ms after its presentation time
  (`mix.delay_ns`). Half level keeps two such entities that stream to
  each other from building up until they clip. An input plays only
  while its talker runs on the entity's media clock; another is muted.
  Nothing is resampled.
- **48 kHz** (`54858f2b`, `759d901d`). `audio-tones-aaf-48k.json` is the
  tones model at 48 kHz. `audio-tones-aaf-48k-mac.json` has one AAF
  input, with fixed channel mappings, the kind macOS can use.
- **The tones' oscillator** in double precision (`afa27da7`).
- **Packets on a device's own loop** (`c56b87a4`, `0b6223cf`,
  `413f4fc1`, `d4d28bab`). `next_packet_due()` says when the next packet
  is due on the media clock. A packet reached too late can be made and
  dropped, so a listener sees one frame missing and no jump. `StartGate`
  holds the streams until gPTP has settled. The Linux tools use none of
  these.
- **AAF packets encoded and decoded whole** (`721beecc`, `cb509962`,
  `4337cb0e`, `b5be93f6`), in place of a sample at a time, with the same
  result to the bit.
- **Platform choices** (`d2732617`, `052fe450`, `5faaeb73`, `9c506dab`,
  `f1740751`, `45b2d039`), with the defaults as 4.0.0 had them:
  `STATUSBAR_GPTP_SOURCE` (`ptp4l`, `told`), `STATUSBAR_STATE_STORE`
  (`files`, `none`), `STATUSBAR_HOST_SENSORS` (`procfs`, `none`),
  `STATUSBAR_IDENTIFY_LED` (`sysfs`, `none`) and
  `STATUSBAR_STREAM_MARGIN` (`stats`, `counts`).
- **Model tools** (`3576d6d1`, `559a7715`, `42c9b04c`, `eb8e0f2c`). The
  cross-check between the Python writer and the C++ reader takes any
  JSON model. `statusbar-descriptor-storage` lists a symbol that comes
  after an index with none.

### atdecc-control (4.0.0 to 4.1.0, 1 commit)

The version bump.

### umbrella

- `docs/HOWTO_NEW_AVB_ENTITY.md` (`3634018`, `64ed40a`, `55e2cc0`): how
  to make a new AVB entity, from the model to a packaged kind and to a
  board.
- The submodules at their 4.1.0 commits, and zephyr at its new main.

## Public API changes

Nothing public was removed.

**Changed:**

- `DynamicAudioMaps` made with no arguments has no room and refuses
  every mapping. Give it a `DynamicAudioMapRoom`, or call
  `make_room()`.
- `Ptp4lLink` and `Ptp4lInstance` are other names for `GptpLink` and
  `GptpInstance`.
- The functions that name and parse an Ethernet back end moved to
  `net_ethernet_backends.hpp`. `net_any_ethernet_port.hpp` still brings
  them in, in a build with the default back ends.
- `TelemetryCounter<>` counts in `itc::Count`, which is `uint64_t`
  unless the build says 32 bits.
- The names `sm` gives for enum values, types and functions end in a
  NUL.

**Added**, beside what What changed names: `nanoavb::ModelTable`,
`ModelSlots` and `MemoryMap`; `encode_aaf_lanes()` and
`decode_aaf_lanes()`; `itc::count_since()`; `identity_handler()` takes a
memory resource.

**A build that lists core's and avb's sources itself**, as a Zephyr
application does, calls `statusbar_platform_headers()` and
`statusbar_avb_platform_headers()` for the headers the choices pick.

## Not changed, and known open

- What 4.0.0 listed as open still is.
- The audio entity runs at 96 kHz only.
- When a macOS host connects to the board, about 1,050 of its first AAF
  frames are counted out of sequence and early. Then the counts stop
  and the stream is clean. The cause is not known.
- The board keeps no state across a reset: its streams must be connected
  again. Its gPTP is a slave only.
- A talker that leaves has the board send each registered controller 8
  notifications at once. It has room for four controllers; with more,
  some notifications are lost.

## Packages beside the release

Not tagged 4.1.0, as they keep their own versions:

- **linuxptp4avb 0.4.9** and **rtkernel**: as they were in 4.0.0.
- **zephyr** (experimental, and outside CI; its README says what that
  means). The new `tones_entity` is the main example, and needs core
  and avb 4.1.0.
  - It runs on a driver and a loop of our own for the Ethernet MAC: no
    Zephyr networking and no Ethernet interrupt.
  - avb's gPTP runs on the MAC's timestamps. The board's reference
    clock is about 0.7 % fast, too far off for gPTP, so its rate is
    measured against the 32.768 kHz watch crystal and corrected.
  - A flood of control frames is shed before it can hold up a stream.
  - Once the entity runs, any memory allocation is a panic.
  - It reports avb's version as its firmware version.
  - `patches/zephyr-4.5.0` has five more fixes for the H7 Ethernet
    driver and gPTP, for the examples on Zephyr's own stack.

## Build, test and verify

- Every change to the packages landed through the CI branch flow. Its
  gates, in order: the commit check on every commit a branch adds; the
  native build and all tests; the house rules on the lines the branch
  changes; the unit tests under AddressSanitizer; the arm64 packages.
- No CI gate builds or checks the zephyr repository. Its applications
  were built by hand against the 4.1.0 core, audio and avb.
- **The board and a Raspberry Pi 5**, cabled directly, the Pi running
  4.1.0's `statusbar-avb-tones` at 48 kHz and serving as gPTP
  grandmaster. AAF and CRF ran both ways for an hour. The board received
  32,191,443 packets and sent 32,617,064; it dropped none and counted
  none late or out of sequence. Its mixer did not lose lock, gPTP made
  no clock step, and the processor was 75 % busy. The tones decoded from
  both ends read the level the mix predicts.
- In that hour the Pi counted no sequence error either. Its late
  timestamp counter, which counts intervals and not frames, rose by 6
  on the AAF input and 1 on the CRF input.
- **The board and a Mac**, cabled directly, for an hour with AAF and CRF
  both ways: 28,309,732 packets made, none late, and no received frame
  lost, late or out of sequence.
- **Streams come back.** With the Pi's entity stopped and started, all
  four streams recovered by themselves. With four controllers registered
  the board sent every notification.
- None of this ran through an AVB bridge or a conformance test, and the
  two-input model on the board leaves it 4 % of its processor.

## Where the detail is

- `docs/HOWTO_NEW_AVB_ENTITY.md`: a new entity, step by step.
- `core/docs/PLATFORM_CHOICES.md`: every platform choice and what it
  picks.
- `avb/docs/MEMORY_BUDGET.md`: the memory map, the budgets and how to
  read them.
- `avb/examples/README.md`: the models.
- `avb/docs/TOOLS.md`: the tools' options and the packaged kinds.
- `zephyr/README.md` and `zephyr/examples/README.md`: the board's
  applications, what is incomplete, and how to build them.
- `zephyr/docs/NUCLEO_H753ZI_MEMORY.md` and
  `zephyr/docs/NUCLEO_H753ZI_CPU_WINS_2026-12-14.md`: where the board's
  memory and time go.
- `zephyr/docs/OWN_ETHERNET_DRIVER.md`: the driver and the loop.
- `RELEASE_4_0_0.md` and the earlier notes (this folder): the previous
  releases.
