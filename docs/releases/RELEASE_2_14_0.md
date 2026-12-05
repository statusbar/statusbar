<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 2.14.0

Released 2026-11-19. What the release contains, what changed in the public
APIs and in behaviour, how it was built and verified, and where the
per-repository detail is.

2.14.0 follows 2.13.0 by two days, from a downstream bench run against it.
One fix matters most: the AF_XDP UMEM registered its TX metadata length
without the flag the kernel has read it under since Linux 6.11, so the
socket opened, the probe passed, and every launch time went out untimed.
The flag is set now and a test registers a length the kernel must refuse.
The rest is in core's realtime module and avb's ptpclient: `lock_memory(true)`
locks later mappings as their pages fault in instead of reading each one in
whole; the real-time stack prefault is a public `prefault_stack()` any
thread can call; `PtpTimer` can prefault its thread's stack; the tests that
count locked pages skip under AddressSanitizer, which pretends to lock; and
`realtime_base_impl.cpp` passes the block-statement gate whole. Nothing on
the wire changes. crypto, audio and atdecc-control carry only the version
bump. The version is minor for the new API and the changed meaning of
`lock_memory(true)`.

Every tag is annotated, on the commit each repository's `main` had when
the version bump landed, pushed by name to the private origin and the
three public mirrors (opensource, codeberg, github), and verified against
all of them.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `2.14.0`                      | `372d8b6` | `4198871` (2.13.0) |
| crypto           | `2.14.0`                      | `bd0300f` | `523548a` (2.13.0) |
| audio            | `2.14.0`                      | `823b5a8` | `8f4b01d` (2.13.0) |
| avb              | `2.14.0`, `wireshark-v2.14.0` | `84e9f0a` | `490e162` (2.13.0) |
| atdecc-control   | `2.14.0`                      | `2c11219` | `57efcbe` (2.13.0) |
| umbrella         | `2.14.0`                      | `d150a65` | `2f9c132` (2.13.0) |

## What changed

### core (2.13.0 to 2.14.0)

- `b62d11e` net: `create_umem_with_metadata()` registers the UMEM with
  `XDP_UMEM_TX_METADATA_LEN` in its flags. Since Linux 6.11 the kernel
  reads `tx_metadata_len` only under that flag, and libxdp passes the
  flags through unchanged, so before this the UMEM had no metadata:
  `open()` succeeded, `probe_tx_metadata()` passed, and every launch time
  written into a frame was dropped. The build's feature check asks for the
  flag too. A kernel too old for it refuses with EINVAL, which the UMEM
  already reads as no metadata, so the probe now probes. The test
  registers a UMEM with a 12-byte metadata length, which the kernel
  refuses only when it reads the field; it needs CAP_NET_RAW and skips
  without it.
- `6577e6f` test: `test::under_address_sanitizer` says whether the
  binary runs under AddressSanitizer, whose runtime reports mlock(2) and
  mlockall(2) success without locking anything. The mapped-file
  `lock_range` test and the timer's mlockall test skip on it instead of
  failing (0 kB locked against 8).
- `7ff0354` realtime: `lock_memory(true)` and `lock_memory_ex(true)` lock
  in two steps, `mlockall(MCL_CURRENT)` and then `MCL_CURRENT | MCL_FUTURE
  | MCL_ONFAULT`, so what is mapped at the lock is read in and every later
  mapping is locked page by page as it faults, where before each later
  mapping was read in whole (a `MappedFile` mapped after the lock pinned
  all of itself). Where `MCL_ONFAULT` does not exist the old flags stand.
  The stack prefault `TimerBase` did for its own thread is
  `realtime::prefault_stack(bytes)` for any thread, and `TimerBase` calls
  it. The oversize blocks in `realtime_base_impl.cpp` are split into named
  helpers and the file passes the gate whole. Tests: residency counted
  with mincore(2) before and after a `lock_memory(true)` (needs the lock
  permitted, skips otherwise), the minor faults a prefaulted thread takes
  using its stack (none), and the capability probes' consistency.

### avb (2.13.0 to 2.14.0)

- `2baede4` ptpclient: `PtpTimer::set_stack_prefault(bytes)`, 0 by
  default, has the timer thread prefault that much stack before its loop;
  the thread's setup is `prepare_timer_thread()`. The test counts the
  first wake's minor faults using 64 KiB of stack after a 128 KiB
  prefault: none on Linux.

### crypto, audio, atdecc-control

Version bump only.

## Downstream: what a tree built on 2.13.0 must change

Nothing in the wire formats and no changed signature. Behaviour: a
process that called `lock_memory(true)` now has its later mappings locked
as they fault in rather than read in whole; a daemon that wanted every
later page resident at once must touch it. AF_XDP launch times now reach
the driver, so a NIC that honours them (igc, i210) sends timed frames
where 2.13.0 sent them at once. New on core: `realtime::prefault_stack()`,
`test::under_address_sanitizer`. New on avb: `PtpTimer::set_stack_prefault()`
and `stack_prefault_bytes()`.

## Build, test and verify

- Everything landed through the CI branch flow (`ci/<name>` built and
  tested on Linux by the cron, cherry-picked onto main, result tag per
  branch): three core branches, one avb branch, then the five version
  bumps.
- Before push, each branch was formatted with the pinned clang-format,
  gated by the block-statement plugin, scrubbed, built and tested on macOS
  arm64 against Homebrew LLVM 23.1.5, and built and tested natively on a
  Linux arm64 node (core 94 of 94 on each branch; the mlockall and UMEM
  tests run there as root, and the ASan skip under `-DENABLE_ASAN=ON`).
  The avb branch's fault count is measured on Linux only; it was built
  and run on macOS against the realtime branch's core, and measured in CI.
- Suites at the tags (macOS counts): core 94, crypto 44, audio 22,
  avb 176, atdecc-control 35.

## Where the detail is

- `core/docs/REALTIME_MODULE.md`: `lock_memory(true)` and the stack prefault.
- `core/docs/MEM_MODULE.md`: `MappedFile` under a process-wide lock.
- `core/docs/NET_MODULE.md`: AF_XDP launch time and the TX metadata probe.
- `RELEASE_2_13_0.md`, `RELEASE_2_12_0.md` and earlier (this
  folder): the previous releases.
