<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.2.0

Released 2026-12-19. What the release contains, what a tree built on 4.1.4
must change, how it was built and tested, and what is not tested.

4.2.0 takes two sources of chance out of the libraries and their unit
tests, and adds new time types to core.

- **No argument defaults to a clock read.** Through 4.1.4, 56
  declarations let a caller leave out the time, and the function then
  read a clock for itself. Every caller now tells the time.
- **Randomness that is not for secrets comes from one seed.** core has a
  small generator that repeats from its seed on every system, and one
  global seed for the program. The MRP timers draw from it, and the test
  framework sets it before every test.
- **New time types in core's realtime module**, beside the ones that
  were there: the difference of two bounded times, a rate ratio as an
  integer, the line from RAW to another clock as a value, and a sample
  of any clock or register taken between two reads of RAW.

It also fixes two faults in core's http code that the undefined
behaviour sanitizer reports.

The version is 4.2.0 and not 4.1.5 because a tree that builds against
4.1.4 may need changes to build against it: see Moving a tree from
4.1.4. The old time types are all still there and none is marked
deprecated. A later 4.x release moves our own callers to the new types
and marks the old ones; 5.0.0 removes them.

An entity that ran 4.1.4 needs no change to its configuration, and its
model ID and saved state are as they were. On the wire the one
difference is which durations the MRP timers draw from their ranges.

## The tags

| Repository     | Tag(s)                      | Commit     | Previous          |
|----------------|-----------------------------|------------|-------------------|
| core           | `4.2.0`                     | `c222a1e`  | `5159a4d` (4.1.4) |
| crypto         | `4.2.0`                     | `ea6a826`  | `c8520d8` (4.1.4) |
| audio          | `4.2.0`                     | `92abfec`  | `69988ab` (4.1.4) |
| avb            | `4.2.0`, `wireshark-v4.2.0` | `a50c78cd` | `6f3ae19` (4.1.4) |
| atdecc-control | `4.2.0`                     | `940f0eb`  | `d26ec6c` (4.1.4) |
| umbrella       | `4.2.0`                     | its tag    | `886f3b8` (4.1.4) |

The umbrella's commit is the one its tag `4.2.0` names: these notes are
in it and cannot give its hash.

## What changed

Each item names commits on main.

### crypto, audio (4.1.4 to 4.2.0, 1 commit each)

The version bump.

### core (4.1.4 to 4.2.0, 14 commits including the version bump)

- **A state machine's event time has no default** (`dd1ab77`).
  `handle_event()` and `start()` of `sm::StateMachine` took
  `event_time = Clock::now()`. The caller now tells the time.
- **A small generator that repeats from its seed** (`934515c`).
  `SeededRandom` is SplitMix64 in eight bytes, with its own range draw,
  `below()`, and `mixed_seed()` to make one seed of several values. The
  standard library's distributions give different values for the same
  seed from one standard library to the next; this gives the same on
  every system, and the tests pin the sequence.
- **One global seed for the program** (`3b32a62`).
  `set_global_seed()`, `initialize_global_seed()` (from
  `std::random_device`, mixed with values the caller adds),
  `ensure_global_seed()` and `seed_from_global()`. A class that needs
  the seed calls the ensure function in its constructor, so no seed is
  passed down through constructors. It is not for keys or nonces:
  `secure_random` is.
- **The test framework sets the global seed before every test**
  (`3b32a62`). The seed is fixed; the environment variable
  `STATUSBAR_TEST_SEED` (decimal) gives another, so the unit tests can
  be run under several seeds.
- **Overflow checks for signed integers** (`2205364`). `safe_arith.hpp`
  gains `signed_can_add()`, `signed_can_subtract()`,
  `signed_can_multiply()`, `signed_product_fits()` and `can_subtract()`.
  Each answers before the operation is done.
- **A bounded time says which timeline it is on** (`e9b221b`).
  `BoundedTime` gains `epoch`, the count of steps of its clock, as its
  last member, and is 24 bytes where it was 16. `checked_add()` and
  `checked_subtract()` on time points give the answer or none.
- **The difference of two bounded times** (`14cb95b`).
  `BoundedDeltaTime` carries the sum of both ends' accuracies, and
  `order()` of two bounded times has three answers: before, after, or
  cannot tell.
- **A rate ratio as an integer** (`e6e1c2a`). `ScaledRate<Shift>` holds
  a rate's offset from one in 32 bits. `RateOffset` covers -975,609 to
  +976,562 ppb and `WideRateOffset` -111,111,111 to +124,999,999 ppb.
  Scaling a delta is one multiply and a shift, with no floating point.
  Each range is the one in which every rate has an inverse of the same
  type.
- **The line from RAW to another clock, as a value** (`3919c98`).
  `RawClockToClock<Clock, Rate>` converts a bounded RAW time to the
  other clock and widens the bound by what the conversion adds.
  `inverse()` gives the `ClockToRawClock` for the way back.
  `PublishedLine` holds a line that one thread writes and others read.
- **Samples and the quality tracker serve any clock** (`f616357`,
  `8c4322e`). `realtime_clock_sample.hpp` pairs a value read between two
  reads of RAW with the RAW time of the read and half the bracket as its
  accuracy. The value may be a clock's time or a register
  (`RawSample`, `ClockSample`); `take_raw_sample()` and
  `take_clock_sample()` keep the narrowest of several tries.
  `ClockQualityTracker<Clock>` is the tracker that was
  `UtcClockQualityTracker`, for any clock; the UTC name stays as an
  alias.
- **An empty view is never handed to memcpy** (`6006d51`). Five copies
  in the http module passed a null pointer for an empty input, and a
  response header with an empty value did the same. Both are undefined
  behaviour.
- **The seqlock test's writer does not starve its readers** (`d93e6ca`).
  A test, not the library: under the sanitizer its readers could wait
  out the test's time limit.
- **Docs** (`c8de840` and in the commits above): `REALTIME_CLOCK.md`,
  `REALTIME_MODULE.md`, `TIME_POLICY.md`, `SEEDED_RANDOM_MODULE.md`.

### avb (4.1.4 to 4.2.0, 5 commits including the version bump)

- **A destructor stops at the latest time told** (`1035a81f`). Six
  entity destructors stopped a running entity at a time read from a
  clock. The host keeps the latest time its control plane was told
  (`last_told()`), and each destructor stops its entity at that time.
- **Every caller tells the time** (`879b22d8`). The tools, the tests
  and the STUN client pass the time they were told or read at their own
  edge.
- **No argument defaults to a clock read** (`70903aa1`). The defaults
  are gone from the entities' `start()` and `stop()`, the kit, MAAP, the
  tone generator, nanoavb and the controller's AEM commands. In those
  commands `now` is the last parameter, so the defaults before it went
  too: a caller with no completion passes `{}`.
- **The MRP timers take their seed from the global seed** (`ff6f1ab4`).
  `TimerScheduler(seed, config)` uses a seed other than 0 as given, and
  for 0 takes one from the global seed where it read
  `std::random_device`. `SeededRandom` replaces `std::mt19937_64`, which
  takes 2.5 KB a port down to 8 bytes.

### atdecc-control (4.1.4 to 4.2.0, 2 commits including the version bump)

- **The controller is told the time** (`f3abdbc`). The tools read the
  clock at their own edge and pass it on.

## Moving a tree from 4.1.4

- **A call that left out the time does not compile.** Pass the time the
  caller was told. The compiler names each call. A program's own loop
  is the place that reads the clock.
- **Three names in core's realtime module changed:**

  | 4.1.4                                    | 4.2.0                                 |
  |------------------------------------------|---------------------------------------|
  | `realtime_utc_clock.hpp`                 | `realtime_clock_quality_tracker.hpp`  |
  | `SystemClockError`                       | `ClockErrorReport`                    |
  | `Config::system_growth_per_second`       | `Config::growth_per_second`           |

  `realtime.hpp` includes the new header. `UtcClockQualityTracker`, its
  `Config`, `observe()`, `sample()`, `quality()` and `read_bounded()`
  are as they were.
- **`BoundedTime` is 24 bytes.** Its new member is last and has a
  default, so code that names the first two members compiles unchanged.
- **A test that depended on what a timer drew** may draw another value.
  The draw now repeats from run to run and from system to system.
- **A tree with changes of its own on 4.1.3 was taken through this in
  a trial.** It met six small conflicts in avb where a signature
  changed, and six calls in its own tests needed a time. Its core met
  two conflicts, in `realtime.hpp`'s include list and in
  `docs/REALTIME_MODULE.md`.

## Public API changes

**Added:**

- core: module `seeded_random` (`SeededRandom`, `mixed_seed()`,
  `set_global_seed()`, `initialize_global_seed()`,
  `ensure_global_seed()`, `seed_from_global()`,
  `global_seed_is_set()`); `test/test_seed.hpp` (`test::seed()`);
  in `safe_arith.hpp` the five checks named above; in the realtime
  module `realtime_bounded_delta.hpp`, `realtime_scaled_rate.hpp`,
  `realtime_clock_line.hpp`, `realtime_clock_sample.hpp` and
  `realtime_clock_quality_tracker.hpp`; `BoundedTime::epoch`.
- avb: `AvbEntityHost::last_told()`, and `start_control_plane()` with a
  time.

**Changed:**

- core: `sm::StateMachine::handle_event()` and `start()` require the
  event time. `SystemClockError` is `ClockErrorReport`, and the
  tracker's `Config::system_growth_per_second` is `growth_per_second`.
  `sizeof(BoundedTime)` is 24.
- avb, atdecc-control: every function that defaulted a time to a clock
  read requires it.
- avb: `TimerScheduler` with seed 0 seeds from the global seed.

**Removed:**

- core: the header `realtime_utc_clock.hpp`; what it declared is in
  `realtime_clock_quality_tracker.hpp`.

## Not changed, and known open

- **Nothing in avb uses the new time types yet.** `ClockSource`,
  `ClockAdapter`, `MonotonicRawLine` and the gPTP time bridge are as
  they were.
- **No program adds its own identity to the global seed.** A program
  that never calls `initialize_global_seed()` gets it from
  `std::random_device` alone at first use. Whether that source differs
  from boot to boot on the NUCLEO board is not checked; two boards
  could draw the same timer durations.
- **Some unit tests still read a clock.** The count of core's and avb's
  tests that read a clock, sleep or wait on real time went from 226 to
  152, in 25 files where it was 39.
- **A New can follow a Lv by exactly 30 s.** After a withdrawal the
  MRP participant holds other values for the hold time and one
  JoinTime, which gives 30 s between the two on the wire and no margin.
  A late pass of the loop could bring it under 30 s as a tester sees
  it. Found with the seeded timers, not changed.
- **`start_control_plane()` without a time** stays for callers outside
  avb; its start time is the epoch.
- **zephyr's `eth_port_demo` does not build** against these mains. The
  other ten apps do.
- What 4.1.4 listed as open still is.

## Packages beside the release

**linuxptp4avb 0.4.9**, **rtkernel** and **zephyr** are as they were in
4.1.4.

## Build, test and verify

- Every change landed through the CI branch flow. Since 2026-12-19 CI
  has two more gates, and each version bump passed both: the unit tests
  under the undefined behaviour sanitizer, and a build of ten zephyr
  apps for the NUCLEO-H753ZI.
- **The whole tree on arm64 Linux**, at the commits under the version
  bumps: all 414 unit tests and 40 functional tests that ctest lists
  pass, and the unit tests pass under ASan and under UBSan.
- **Several seeds.** The unit tests pass on Linux under the seeds 0, 1,
  7, 1000003 and 2^64-1, and on macOS under five as well. Tests pin the
  generator's reference sequence and the first timer draws of one seed.
- **Faults planted one at a time** each failed a test or a
  `static_assert`: 30 in the time types, samples and tracker, 5 in the
  seed code, 3 in the MRP timers.
- **The time types against the old line.** A seeded test drives
  `MonotonicRawLine` and `RawClockToClock` together. The integer forms
  were checked against 128-bit arithmetic at compile time.
- **The http faults:** the new tests fail on the old sources under the
  sanitizer.
- **On a board.** The `tones_entity` firmware built against core with
  the time types, and again with the global seed and the seeded MRP
  timers, ran on a NUCLEO-H753ZI: synchronized and streaming both ways.
- **Not tested:** no Linux node was updated to 4.2.0 before the release.
  The seeded MRP timers ran on the board and in the tests, and on no
  network with a third-party bridge. The new time types are exercised
  by their own tests only.

## Where the detail is

- `core/docs/TIME_POLICY.md`: who reads a clock and who is told.
- `core/docs/REALTIME_CLOCK.md` and `REALTIME_MODULE.md`: the time
  types, old and new.
- `core/docs/SEEDED_RANDOM_MODULE.md`: the generator and the global
  seed.
- `RELEASE_4_1_4.md` and the earlier notes (this folder): the previous
  releases.
