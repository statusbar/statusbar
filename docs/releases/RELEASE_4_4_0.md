<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.4.0

Released 2026-12-31. What the release contains, what a tree built on 4.3.0
must change, how it was built and tested, and what is not tested.

4.4.0 is about periodic work that comes late, and about finding out why.

- **A periodic timer can be held to a timing contract.** The contract
  says how often it is called, how late a call may be, how long one may
  work, and what to do about the calls a stall held up. The AVB entity
  programs use it.
- **What some logic was told and did can be recorded and replayed**,
  without its network or its clock. The STUN client is the first to do
  it.
- **A bridge says what an audio slip came from**: packets that came
  late, packets that were read late, or packets that never came.
- **arm64 packages run on boards other than the one that built them.**
  Packages built from 4.3.0 can hold programs that stop with an illegal
  instruction on a Raspberry Pi 5.
- **What a network or a device can make a controller hold has a limit.**
  4.3.0 left this open.

The model ID and the saved state of an entity are as they were.

**Upgrade if you built arm64 packages from 4.3.0, or if you run a bridge
where the grandmaster can change.** See
[Defects closed](#defects-closed).

## The tags

| Repository     | Tag(s)                      | Commit     | Previous           |
|----------------|-----------------------------|------------|--------------------|
| core           | `4.4.0`                     | `6584a67`  | `998b7d7` (4.3.0)  |
| crypto         | `4.4.0`                     | `df6396a`  | `b67b272` (4.3.0)  |
| audio          | `4.4.0`                     | `6bbc292`  | `33c2824` (4.3.0)  |
| avb            | `4.4.0`, `wireshark-v4.4.0` | `0e4bc51a` | `98f2053a` (4.3.0) |
| atdecc-control | `4.4.0`                     | `ba791cc`  | `e8f1888` (4.3.0)  |
| umbrella       | `4.4.0`                     | its tag    | `5c4a64c` (4.3.0)  |

The umbrella's commit is the one its tag `4.4.0` names: these notes are
in it and cannot give its hash. audio has no change but its version.

## Defects closed

- **An illegal instruction on a Raspberry Pi 5** (crypto `e2a1733`). A
  native arm64 build used every instruction of the machine it ran on,
  and so did the packages. Built on a newer processor, they held SHA-3
  instructions that a Cortex-A76 does not have. A program that made a
  CMAC stopped there. Packages now take the ARMv8 baseline with the AES
  and SHA-256 instructions.
- **A bridge that sent silence after a step back of gPTP time** (avb
  `3999d06d`). Received audio that was queued before the step was due
  far in the future and held up all that followed, until a restart.
  Audio that is due more than 100 ms ahead is now dropped and counted.
- **Frames out of order after a stall** (avb `921dba52`, `4d13448e`). On
  a Raspberry Pi 5 a stall of 3 ms filled the queue of frames that wait
  to leave, and later frames went before them.
- **The STUN client's default timeouts were never set** (avb
  `3ef44857`). A lost request ended the session at once or was never
  sent again. They are 500 ms and 6 tries.
- **`statusbar-nanoavb` ended with a segmentation fault at each start**
  (avb `f3dc6809`).
- **A controller tool's command with no answer never timed out** (avb
  `d27d6a21`).
- **An AES3 stream was taken for one that can be decoded**, and what was
  handed on was whatever lay in memory (avb `42c42bba`).
- **A SET_CONTROL with several values could be half applied** on the
  Nadia proxy, when a later value was out of range (atdecc-control
  `3e5a8ce`). A value that is no finite number is refused (`7f5d1b8`).
- **Text that is no number was read as one** in scenes, in what a device
  reports and in what a web client sends (atdecc-control `8571e1a`,
  `10ecf25`, `39cf8bb`).
- **libc++'s `std::format_to` overflow is patched in every clang build**,
  not only under this project's toolchain file (core `050c498`).

## Timing contracts

- **`realtime::TimingContract`** holds the terms: the period, how early
  and how late a call may be, the budget for one call, how long the
  calls may hold the core, and what to do when they are late.
  `check_contract()` refuses terms that cannot be kept (core `387fa6e`,
  `16508bd`).
- **`CatchUp`** makes each call a stall held up, and tells it the time it
  was for. **`SkipLate`** drops what can no longer be in time, and tells
  the next call how many were dropped.
- `realtime::Timer`, `realtime::AnyTimer` and `ptpclient::PtpTimer` each
  take one (core `f0a8718`, `670ab28`; avb `a301de2e`). **The forms
  without a contract stay and behave as before.**
- **A blown contract is told to the program**, with how many cycles were
  missed. An almost blown one is counted, past a line the program can
  set (core `df0a2c6`). The last 64 calls before either are kept for
  another thread to read (core `9909252`, `da30507`).
- **The entity programs' timers have contracts** (avb `a2fb5875`,
  `706d5321`, `f067901b`). The media timer catches up and the receive
  and transmit timers skip. The options are `media_timer.contract`,
  `media_timer.budget_us` and `media_timer.longest_stall_us`. An entity
  whose options allow no contract says why and runs without one.
- **Two programs for choosing the numbers** (core `bd0fc5d`, `fb1e90f`).
  `statusbar-realtime-contract` runs one timer under a contract and says
  how it was kept. `statusbar-realtime-scatter` disturbs the caches and
  the memory while it does.

`docs/TIME_POLICY.md` in core has the rules and how to choose between the
two policies. `docs/PTP_WAKE_TIMING.md` in avb has what a `PtpTimer` does
while there is no grandmaster and when one returns.

## Record and replay

- The new **`replay`** module in core records, in order, what some logic
  was told and what it did. A replay runs the same logic on the
  recording and names the first entry where it did something else (core
  `49f612c`).
- `statusbar-stun-client-tool` takes `--record` and `--replay` (avb
  `b80ad3a9`, `a4ab326d`).
- A recording holds real traffic. Its file can be read by its owner
  only. Keys are left out of it, and a replay has to be given them.

## Why a bridge slipped

A bridge's `[lanes]` line now has the frames each kind of slip cost, the
blocks that came after they were due and how late the latest of them
was. The counts of its receive and transmit timers are printed each
second (avb `3292742a`).

A new page, `docs/AVB_PORT_TRAFFIC.md` in avb, says how to read them. It
also says how to keep a Raspberry Pi's other traffic off its AVB port,
where it can make streams late.

## Limits in the controllers

Each is a default that a program can set, and each tool has an option for
those that apply to it (avb `cdaca8d6`, `18e30d99`; atdecc-control
`ec7ef36`, `6588c1f`):

| What | Default |
|---|---|
| Descriptors of one type | 60,000 |
| Descriptors of one configuration | 100,000 |
| Streams of an entity, each way | 256 |
| Stream connections | 4,096 |
| Audio mappings in a list | 4,096 |
| Entities in the enumerator | 1,024 |
| Messages that wait for one browser | 4 MiB |
| Names a device reports that are not in its schema | 1,024 |

What is past a limit is refused and counted, and what is kept stays.

## AM824 header values follow IEEE 1722-2025

An AM824 talker sends the values that IEEE 1722-2025 has for a stream
whose source is on the AVTP network (avb `2a469586`). This changes what
is on the wire.

- `channel` is 31 (5.2.5). It was 0.
- SID is 63 (5.4.3.3). It was 0.
- SYT is FFFF in every AVTPDU (5.4.4.4). It was a cycle time in each
  AVTPDU that has a timestamp. The time of a data block is in
  `avtp_timestamp`, as it was.

No record named a device that needed the old values. An AM824 audio
interface took a 96 kHz stream with the new values and locked its clock
to it, as it does with the old ones. Audio through it was not measured.
The listener reads none of the three fields.

An AM824 AVTPDU with no data blocks, which a talker in blocking mode
sends, is no longer counted as a sequence gap by the input (avb
`363cb07a`). A test reads the three values as octets of the AVTPDU (avb
`0e4bc51a`).

## Security options that are not in the standard

This stack has some IEEE 1722 security options that no standard has and no
working group has approved. They now stand apart from the standard's (avb
`331b0683`), in a namespace `experimental` and two headers of their own:
`avtp/avtp_experimental.hpp` and
`avtp_crypto/avtp_crypto_experimental.hpp`.

- They are AES-GCM-SIV for AEF, ED25519 for ESCF, ECC2 and ECC3 for EECF,
  and the key types 4 to 9. IEEE 1722-2025 and IEEE 1722.1-2021 reserve
  their numbers. A comment in 4.3.0 said that AES-GCM-SIV was from the
  standard. It is not.
- The functions for the standard's options refuse the reserved numbers.
- The Wireshark dissector, the frame printers and the crypto tool mark
  each as experimental.

No entity, bridge or controller program uses them. ECC1 and ECSSA over
P-256 are as they were. `docs/IEEE_1722_CRYPTO_AMENDMENT.md` in avb has
the table of what is in the standards and what is not.

## Also new

- **What cannot be opened says why.** `create()` or `open_status()` gives
  the error for the TCP and HTTP servers, `NotificationPipe`, `FileSink`
  and the widget bridge. A wrong interface name is no longer reported as
  a want of root (core `d35cf85`, `110946a`, `e2198b5`; avb `bc7e4be2`;
  atdecc-control `9fe37e2`, `750bd33`).
- **`timeline::ToldClock`** is the type of the time a program's logic is
  told, and `net::TimedPollable` is a port that is told it as a time
  point (core `c5b9576`, `eb817a7`).
- **`net::read_told_time()`** reads that time where a program starts and
  stops (core `cd6f9b4`).
- **The block size check** no longer counts a `using` or a
  `static_assert` (core `15dda17`).

## What a tree built on 4.3.0 must change

Most trees need no source change. The 4.3.0 releases of audio, avb and
atdecc-control were compiled as they are against this release's
libraries: no error, and all of their unit tests pass (26, 274 and 36).

- A program that uses an experimental security option includes
  `avtp_crypto_experimental.hpp` and names it in the namespace
  `experimental`. AES-GCM-SIV has `aef_gcm_siv_encrypt()` and
  `aef_gcm_siv_decrypt()`, and `aef_encrypt()` has no nonce counter any
  more.
- `OfflineControllerService` in atdecc-control is made by `create()`,
  which gives the service or the error. Its public constructor and
  `valid()` are gone.
- `ControllerSimple::MAX_DESCRIPTORS_PER_CONFIGURATION` is gone. The
  number is in `ControllerLimits`.
- A tripwire captures a kernel trace only in a build made with
  `STATUSBAR_REALTIME_TRACE=ftrace`, and only when `enable_tracing` is
  set, which is false by default now. It fires and is reported either
  way (core `e878fe5`).
- A test or a tool that expects 0, 0 or a cycle time in the `channel`,
  SID or SYT of an AM824 talker's AVTPDU has to expect 31, 63 and FFFF.

To be ready for 5.0.0, a program calls `net::read_told_time()` where it
called `sm::Clock::now()`. `sm::Clock` has no `now()` there. Timers
without a contract also go in 5.0.0.

## How it was built and tested

- Every change passed CI before it reached main: the build and the tests
  on x86_64 Linux, an arm64 Linux build, a run with the undefined
  behaviour sanitizer, and the build of the Zephyr applications.
- The release's own commits were built and tested in two more ways:

| Unit tests passed | core | crypto | audio | avb | atdecc-control |
|---|---|---|---|---|---|
| Mac, release build | 129 | 44 | 26 | 281 | 40 |
| arm64 Linux, debug build | 129 | 44 | 26 | 278 | 40 |

- The functional tests passed on arm64 Linux: core 26, audio 2, avb 20,
  atdecc-control 6. crypto has none.

- The avb unit tests were run on two Raspberry Pi 5 boards and a Radxa
  ZERO 3E, with crypto built as the packages are: 261 of 261 test files
  passed on each. With the flags of before, 7 of them stopped with an
  illegal instruction.
- arm64 packages of this release's code, before its version number, were
  installed on six Raspberry Pi 5 nodes. No program or library in them
  has a SHA-3 instruction.
- arm64 packages with the version 4.4.0 were then built and installed on
  the two of those nodes that bridge AM824 and AAF. An AM824 audio
  interface takes the stream of each and keeps its clock locked. These
  packages have no SHA-3 instruction either.
- The new counts of a bridge were tried on a Raspberry Pi 5 whose
  receive core, and then its talker's core, was held for 3.5 ms. Each
  gave the counts described above.

## What is not tested

- The 4.4.0 packages were built one commit before avb's tag. That commit
  adds a test and changes no program.
- The board applications were built and not run.
- The nodes had run this code for less than a day at the release.
- On an AVB port shared with other traffic, where in the kernel the time
  goes is not known.
- The tidy plugin's own tests ran with LLVM 22. CI builds the plugin
  with LLVM 21 and does not run them.
