<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.3.0

Released 2026-12-27. What the release contains, what a tree built on 4.2.1
must change, how it was built and tested, and what is not tested.

4.3.0 is about values that come from outside a program: a packet, a
file, a command line, a device's answer, a number from a driver.

- **A value from outside is tested before anything is computed from
  it.** Lengths, counts, times and sizes were followed from where they
  enter to where they are used. Each place where one could overflow, be
  cut to a smaller type, or read past a buffer now tests it first and
  refuses, drops or counts it.
- **A release build no longer promises the optimizer what an assert
  says.** `STATUSBAR_ASSERT` in a release build used to be a promise,
  and a broken one deleted the tests that followed it.
- **Unchecked calls can be found by a tool.** A new clang-tidy check
  asks each caller of an `_unchecked` function to show that the size
  was tested. A new span type keeps a tested length in its type.
- **What a file or a peer can make a program hold has a ceiling.**
  Config files, state files, stored models, audio mappings, RSS tables,
  matrices and device lines each have one.
- **One wrong time does not stop a stream.** Clock recovery, redundant
  pairs, asCapable and the tunnel each leave out a single stray value
  and follow a change only after a run of values that agree.
- **PipeWire can be an entity's local audio**, in builds that ask for
  it.

The model ID and the saved state of an entity are as they were. A
program may now refuse to start on an option it used to misread: see
[What a program refuses now](#what-a-program-refuses-now).

## The tags

| Repository     | Tag(s)                      | Commit     | Previous           |
|----------------|-----------------------------|------------|--------------------|
| core           | `4.3.0`                     | `998b7d7`  | `b2d1512` (4.2.1)  |
| crypto         | `4.3.0`                     | `b67b272`  | `3a68128` (4.2.1)  |
| audio          | `4.3.0`                     | `33c2824`  | `390965a` (4.2.1)  |
| avb            | `4.3.0`, `wireshark-v4.3.0` | `98f2053a` | `f4d4817f` (4.2.1) |
| atdecc-control | `4.3.0`                     | `e8f1888`  | `219abc4` (4.2.1)  |
| umbrella       | `4.3.0`                     | its tag    | `a7182e8` (4.2.1)  |

The umbrella's commit is the one its tag `4.3.0` names: these notes are
in it and cannot give its hash.

## Asserts

`STATUSBAR_ASSERT(expr)` states what a caller owes. It has three forms:

| Build | 4.2.1 | 4.3.0 |
|---|---|---|
| Debug (no `NDEBUG`) | `assert(expr)`, then `[[assume(expr)]]` | the same |
| Hardened (`ENABLE_HARDENING`) | a check that traps | the same |
| Release (`NDEBUG`) | `[[assume(expr)]]` | compiled, never evaluated, nothing promised |

In 4.2.1 a release build took the expression as a fact. A test of the
same fact after the assert was deleted, so with a size of 3,

    STATUSBAR_ASSERT(size >= 4);
    return (size >= 4) ? 4 : 0;

gave 4. It now gives 0 (core `f93a4bd`).

- `STATUSBAR_ASSUME(expr)` is new and has the old release meaning. It is
  for a fact that buys better code where no type can carry it, and each
  use has to show the fact true at the call. Nothing in the libraries
  uses it.
- An assert is no guard. A value from outside is tested by real code
  before it gets near one.
- Two asserts about time values became behaviour with a counter.
  `PresentationSlotMap` stores nothing for a time before zero and counts
  it in `refused_times()` (core `ab3502a`). In a release build such a
  time gave an index outside the array, and the tunnel's times arrive in
  packets. `MonotonicRing` does not record a timestamp before its last
  and counts it in `refused_backward()` (avb `f53c0a28`).

A build that defines no `NDEBUG` keeps live asserts. That includes the
Zephyr example applications as they are configured today.

## Bounds checking

- **`ProvenSpan<N>` and `ProvenMutableSpan<N>`** (core `26dd1b9`) view
  exactly N octets. One is made from a buffer of unknown length only by
  `of()`, which tests the length, or from a `std::array`. A part that
  does not fit does not compile. `protocol::load<T>()` and
  `protocol::store()` take one and have no precondition. For a header
  read after one test the compiler makes the same code as for the
  unchecked pair. `load_unchecked()` and `store_unchecked()` stay.
- **`statusbar-unchecked-calls`** (core `ffd4157`) is a check in the
  tidy plugin. It accepts a call of an `_unchecked` function when the
  caller is one too, when the buffer's type holds enough octets, or when
  a test of the size stands on every way to the call. It reports every
  other call. It is on in no repository until its `.clang-tidy` names
  it. See `docs/BUILD_SYSTEM.md` in core.
- **Each unchecked call in core and avb was looked at** (core `c4e3ce4`,
  avb `e7433686`). Those the check cannot follow say in a comment where
  the size was tested. Three calls in avb are left without one.
- **`acmp_serialize_2016()` writes nothing into a short buffer** and
  gives back an empty span (avb `49578efe`). It asked for 96 octets in
  its comment and tested nothing. Every caller in the tree gave 96.
- **The memory pools check their sizes** (core `fb2a0d9`). A block size
  near the largest `size_t` rounded up to a stride of 0.
  `PoolBlock::allocate()` takes an optional alignment (core `c33da05`),
  for bytes that vector code reads or that must not share a cache line.
- **`pmr_make_unique()` gives its storage back** when the constructor
  throws (core `3dd6a19`).

Reads or writes outside a buffer that this release closes:

- A pcapng block that claims more captured bytes than it holds gave the
  bytes of the blocks after it as a packet (core `e042071`).
- On a Mac, a BPF read whose last frame was unpadded could be walked
  past its end (core `8303f29`).
- A colbin row wider than the last grow of its file was copied past the
  mapping (core `d1cf218`).
- A flat trie image with a bad child range was read past its end before
  it was refused (core `362a95f`).
- A histogram range too wide for 64 bits made `snapshot()` write past
  its array (core `368274d`).
- A CLOCK_DOMAIN, VIDEO_MAP or SENSOR_MAP with a damaged count in a
  model file was served from past the end of its struct (avb
  `e9d32d4d`).
- A tunnel packet size that does not fit was held off only by an assert,
  and wrote past a buffer in a release build (avb `bd7eb5c9`).
- A PipeWire chunk that ends past its plane was read past the mapping
  (audio `07c88e6`). This module is new in 4.3.0.

## Values from outside

### From the network

- A Sync's and a Follow_Up's times are bounded before use. A pair that
  cannot be a time moves no clock (avb `2806fae2`).
- AM824 and AAF presentation times hold across 2^32 samples, which is
  24.855 h at 48 kHz (avb `f042d717`, `3981a11d`). A listener's packet
  count stops at its highest value and does not return to zero (avb
  `219308d1`).
- An AM824 version 1 header of more than 255 data blocks is read as it
  is declared (avb `91fcaf42`).
- The controller TUI takes only the audio map answer it asked for (avb
  `3306e27f`).
- A plain GET on a WebSocket path is answered once. One request could
  hold the reactor's thread (core `8b79b27`). Blank lines before a
  request line count toward its limit (core `7ae65f3`).

### From a device or a browser client

- A device's number is cast only to a type that holds it, and a device's
  line has a longest length of 65,536 octets (atdecc-control `1893c01`,
  `b2a380b`).
- A widget client's control, cell and stream numbers are whole numbers
  in range or are refused. `"control": 65536` used to set control 0
  (atdecc-control `16dc592`).

### From the kernel and its drivers

- The PACKET_MMAP and AF_XDP ports test their configured sizes and each
  slot header or descriptor (core `2c9c8af`, `42ae97c`).
- A PHC or kernel time that is no time is no reading (avb `f2ddb5a7`,
  `75091e96`).
- `clear_rx_flow_rules()` refuses a range that passes the last location.
  Such a range removed rules outside it (core `7fe54f3`).

### From a file or a command line

- `text::whole_number<T>()` and `text::real_number()` read all of a text
  or none of it (core `6d15ed3`). The tools read their numbers with
  them, so `1x` is not 1 and `abc` is not 0 (avb `4bd4cd17`, audio
  `139bff9`, atdecc-control `ddfb878`).
- No exception leaves `ArgumentSpecs::apply()` (core `3fdb074`).
- A model whose streams cannot be made is refused (avb `ef1f0d85`).

## Ceilings

Each is a default. The last column says how a program gives its own.

| What | Default | Its own number |
|---|---|---|
| Config file | 1 MiB | `toml::ParseLimits` |
| Segments in one config key | 16 | `toml::ParseLimits` |
| RSS table | 4,096 buckets | a form of `rss_indirection()` |
| Dynamic audio mappings in one entity | 4,096 | a form of `make_room()` |
| Stored model file | 16 MiB | given when the store is made |
| Saved state file | 1 MiB | a constant |
| Sensor file | 64 KiB | a constant |
| Cells of one matrix in the widget bridge | 1,048,576 | a constant |
| Control points of one Nadia design | 1,048,576 | a constant |

(core `84b87a5`, `3442743`, `8d4c857`; avb `3630f431`, `e0f5f9fb`,
`c2027dfb`; atdecc-control `9d3176a`, `99753e5`)

## Stray times

A single value that cannot be right is left out, and a run of values
that agree is followed:

- **Clock recovery** ignores a timestamp more than 50 ms from the last
  one. Three in a row that go on from each other start it afresh (avb
  `9c7129b7`).
- **A redundant pair** is not silenced by one far time from either
  network (avb `f15e2897`).
- **asCapable** goes after three exchanges in a row that are lost or out
  of range, not after one long link delay (avb `f8fd5a71`).
- **The media rate** leaves out a pair that is out of order (avb
  `053d91f5`).
- **The tunnel** takes its time from the entity's time reference and
  follows a new timeline after ten seconds of good readings (avb
  `5c55a463`, `c3a6f34f`).

## Also new

- **Local audio through PipeWire** (audio `b8703d7`, avb `aefd8458`,
  `b5b315a4`). The tones program can play to a PipeWire sink and capture
  from a source, matched to the media clock's rate. It is built with
  `STATUSBAR_ENABLE_PIPEWIRE` in audio and `STATUSBAR_AVB_ENABLE_PIPEWIRE`
  in avb, and packaged as `statusbar-avb-pipewire`.
- **Each AVB interface has its own link speed and latency** (avb
  `14b658a5`).
- **`milan.recheck_adp_on_grandmaster_change`** looks again at an
  advertisement that was ignored because it named another grandmaster
  (avb `620eec43`). Off by default.
- **A max transit time of zero** puts the default back, as IEEE
  1722.1-2021 7.4.77.1 says (avb `999bc1f4`).
- **33 or 34 streams in one direction** no longer end an entity while it
  is built (avb `201c763c`).
- **ALSA playback starts on a kernel device**, `hw:` or `plughw:` (audio
  `0660d11`).
- **The widget bridge** takes `--listen`, serves its installed site by
  default, and has a launchd agent for a Mac (atdecc-control `6ee4a00`,
  `7b3ba66`).
- **Typed times** stand beside the counts through the media clock, the
  time bridge and the tunnel. The older forms stay.
- **ptp4l** (umbrella `5458a37`) ends a message at its `messageLength`,
  so it takes a Follow_Up with octets after it.
- **Two more tidy checks**, `statusbar-explicit-parentheses` and
  `statusbar-condition-terms`, on only where a repository asks (core
  `a65529b`, `e992302`).
- Most long blocks are split into named functions, and SQLite is no
  longer used by anything.

## What a program refuses now

A command line or a config file that 4.2.1 misread may stop a program
that used to start. Look at these before an upgrade:

- **A choice option takes only a value on its list** (core `78ea967`). A
  misspelled choice ran the default and said nothing.
- **A number outside its option's range stops the program** (core
  `9b27ced`, avb `1fd06569`). `--vlan_id=65538` was taken as 2.
- **A number is read whole.** `10ms` is not 10.
- **An entity ID on a command line of atdecc-control's tools is hex
  digits**, with or without `0x`. One with colons is refused.
- **The EtherType of the BPF dump tool and the send probe is hex**, as
  their help says. A decimal number is no longer taken.
- **A config file past the ceilings above** is refused whole, and so is
  a real number such as `1e999`.
- **A model with a stream that cannot be made** is refused.

## What a tree built on 4.2.1 must change

Most trees need no source change. The 4.2.1 releases of audio, avb and
atdecc-control were compiled as they are against this release's
libraries: no error, and all of their unit tests pass (23, 244 and 33).

- Two headers are gone from avb: `udptun/udptun_gptp_clock_source.hpp`
  and `udptun/udptun_time_source.hpp` (avb `e60edf04`). A program that
  made its own tunnel session from them hands the session its absolute
  time instead. The entity programs and tools do this already.
- A setter given to `add_choice()` is no longer called for a value that
  is not on the list, so a default inside the setter for unknown names
  is never reached.
- Code that counted on `STATUSBAR_ASSERT` to make a release build faster
  uses `STATUSBAR_ASSUME`.

## How it was built and tested

- Every change passed CI before it reached main: the build and the tests
  on x86_64 Linux, an arm64 Linux build, a run with the undefined
  behaviour sanitizer, and the build of the Zephyr applications.
- The last changes, those to the asserts and the unchecked calls, were
  also built and tested in two more ways, with warnings as errors:

| Unit tests passed | core | crypto | audio | avb | atdecc-control |
|---|---|---|---|---|---|
| Mac, release build | 121 | 44 | 26 | 274 | 36 |
| arm64 Linux, debug build | 121 | 44 | 26 | 271 | 36 |

- The functional tests passed on arm64 Linux: core 26, audio 2, avb 19,
  atdecc-control 6. crypto has none.
- `statusbar-unchecked-calls` was tried against itself. Each size test
  it had accepted, 32 of them, was changed in two ways so that it no
  longer proved anything, and the check reported the call all 64 times.
- The three Zephyr applications for the NUCLEO-H753ZI build, and their
  flash sizes did not grow with the last changes.

## What is not tested

- The new check's own tests ran with LLVM 22 and 23. CI builds the
  plugin with LLVM 21 and does not run those tests.
- The new release form of `STATUSBAR_ASSERT` was built and tested on a
  Mac. CI and the Linux runs build with asserts on.
- The board applications were built and not run for this release.
- The limits were tested with values made for the tests. No real device
  that sends such values was used.
- The controllers have no ceiling yet on how many entities, descriptors
  and names they keep from what a network sends.
