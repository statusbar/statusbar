<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.2.1

Released 2026-12-20. What the release contains, what a tree built on
4.2.0 must change, how it was built and tested, and what is not tested.

4.2.1 fixes an entity on two AVB interfaces, says why a stream port
refuses frames, and makes it possible to mark an old form and to build
without it.

- **An entity on two AVB interfaces keeps working when interface 0's
  network fails.** Bench runs with two units, each on two networks,
  found five places where interface 1 depended on interface 0: the
  entity's state, the tu bit, the hold on a redundant pair's leg, the
  read of a talker's offset, and the tools' final status.
- **A refused stream frame is counted by its cause.** A raw socket send
  the kernel refuses is named by its errno, the talker counts "would
  block" and "no buffer space" beside the total, and a stream port
  warns when its frames reach a TX queue that is in launch-time mode
  and carry no launch time.
- **An old form can be marked, and a build can leave the old forms
  out.** Two build switches, a mark and a gate. Two old forms are
  marked: the three members of a timer event that `scheduled` replaces,
  and the control plane start that is told no time.
- **Three unit tests no longer depend on how busy the host is.**

An entity that ran 4.2.0 needs no change to its configuration, and its
model ID and saved state are as they were. On the wire an entity on one
AVB interface behaves as it did. An entity on two sets tu on interface
1's streams by interface 1's own grandmaster, and reads the talker
offset of a sink on interface 1 through interface 1.

## The tags

| Repository     | Tag(s)                      | Commit     | Previous           |
|----------------|-----------------------------|------------|--------------------|
| core           | `4.2.1`                     | `b2d1512`  | `c222a1e` (4.2.0)  |
| crypto         | `4.2.1`                     | `3a68128`  | `ea6a826` (4.2.0)  |
| audio          | `4.2.1`                     | `390965a`  | `92abfec` (4.2.0)  |
| avb            | `4.2.1`, `wireshark-v4.2.1` | `f4d4817f` | `a50c78cd` (4.2.0) |
| atdecc-control | `4.2.1`                     | `219abc4`  | `940f0eb` (4.2.0)  |
| umbrella       | `4.2.1`                     | its tag    | `26072d4` (4.2.0)  |

The umbrella's commit is the one its tag `4.2.1` names: these notes are
in it and cannot give its hash.

## What changed

Each item names commits on main.

### crypto, audio, atdecc-control (4.2.0 to 4.2.1, 1 commit each)

The version bump.

### core (4.2.0 to 4.2.1, 8 commits including the version bump)

- **A change may not add a use of a retiring name** (`afe5e0a`).
  `check-retiring-names.sh` refuses a change that adds a use of a name
  listed in `retiring-names.txt`, and says what to use instead. It
  looks only at the lines a change adds. The list is empty: a name goes
  on it when its replacement is on main.
- **Old forms are marked, and a build can leave them out** (`35414df`).
  A declaration that the next major release removes stands in a region
  (`STATUSBAR_HAS_DEPRECATED_API()`) and carries
  `STATUSBAR_DEPRECATED("use ...")`. `ENABLE_DEPRECATED_API` (ON) keeps
  the old forms; OFF compiles the regions out, which is the build the
  next major release gives. `ENABLE_DEPRECATIONS_AS_ERRORS` (OFF) says
  whether a use of a marked declaration is a warning or an error.
- **A timer event tells its scheduled wake as one bounded time**
  (`10f406b`). `TimerEvent::scheduled` is a `BoundedTime` on the
  schedule's clock: the instant, how accurate the clock was at it, and
  its timeline. The members `scheduled_time`, `accuracy` and `timeline`
  and `scheduled_time_ns()` stay in a region for old forms. A timer
  fills both.
- **A refused raw socket send is named by its errno** (`1c87f8e`).
  `NetError` gains `no_buffer_space` for ENOBUFS, which was reported as
  `send_failed`. EAGAIN is `would_block` as before. The test port can
  refuse its commits with a chosen error (`refuse_commits_with()`).
- **The launch-time queue a port's untimed frames reach can be asked**
  (`cad082b`, `3d9b853`). `tc::timed_queue_reached(ifindex, path)`
  reads the interface's `mqprio` root and looks for an offloaded `etf`
  on each queue the frames can reach. It only reads and needs no
  privilege. `AnyEthernetPort::honours_launch_time()` says whether a
  port's frames carry a launch time, and
  `AnyEthernetPort::untimed_frames_reach(path)` puts the two together
  for an open port. A build whose ports are the network driver's
  answers "none" and links no `tc` source.
- **The triple buffer thread tests count their work and read no clock**
  (`9dba4f8`). Two unit tests looped until a deadline and then expected
  a number of handoffs. With eight busy loops beside them, 11 of 25
  parallel runs failed on an arm64 Linux host. The same load now gives
  none in 25.

### avb (4.2.0 to 4.2.1, 12 commits including the version bump)

- **Interface 0 losing its grandmaster holds no pair leg**
  (`2b5cb548`). The gate that keeps interface 1's inputs out of their
  redundant pairs counted the loss of interface 0's grandmaster as a
  change. Interface 1's leg was then held for a second at the moment it
  was the only leg, and nothing was rendered.
- **Each AVB interface's streams carry tu by its own grandmaster**
  (`04d3a04c`). The talker kept one record for all of its streams, fed
  from interface 0. It keeps one per AVB interface:
  `notify_grandmaster_changed(avb_interface, now)`,
  `notify_grandmaster_lost(avb_interface)`,
  `timestamp_uncertain(avb_interface, now)` and
  `wake_timestamp_uncertain(avb_interface)`. A grandmaster that comes
  into force on interface 0 still opens the window on every interface,
  since the media clock is on interface 0's gPTP time.
- **An entity on two interfaces is Ready while either is**
  (`3a1f0754`). `AvbEntityHost::entity_state_string()` is the state of
  the interface that has come furthest. The bridge, the tones entity,
  the audio entity and the tone generator report it from
  `state_string()`; `state_string(i)` is each interface's.
- **A sink's talker offset is read on the sink's interface**
  (`f990c24a`). The kit read every Milan sink's talker offset
  (GET_MAX_TRANSIT_TIME, else GET_STREAM_INFO) through interface 0.
  Each AVB interface has its own reader, and each ATDECC handler ticks
  its own controller side.
- **The runner says each interface's state as it changes**
  (`be3cd6e7`). The tools' final status read the entity after the tool
  had stopped it, so it ended with "Interface 0 State: Down" with both
  links up. The states are read as the main loop ends. In verbose mode
  the loop says each interface's change.
- **A refused stream frame is counted by its cause** (`d2d81315`).
  `PortRefusals` gains `tx_commit_would_block` and
  `tx_commit_no_buffer_space`, shown after the counts the status line
  always had.
- **A stream port warns of a launch-time queue it cannot use**
  (`3b80ae68`). An entity that opens a stream port asks the port
  whether its frames reach a queue in launch-time mode with no time on
  them, and warns on its control log when they do. The port stays open.
- **The control plane start that is told no time is marked**
  (`947f4734`). `AvbEntityHost::start_control_plane()` without a time
  starts the host at the epoch. It stands in a region for old forms and
  carries the mark.
- **The AVTP send test reads the scheduled wake from `scheduled`**
  (`ed0a1321`). With this the package builds against a core that has
  its old forms compiled out.
- **The loss snapshot test waits for its reader before it publishes**
  (`992a3263`). It failed in 4 of 36 parallel runs on a loaded host.
- **Docs** (`7b38faaa`): `ENTITY_CONSTRUCTION_KIT.md` says what two
  interfaces do with inputs and state.

## Moving a tree from 4.2.0

- **A use of a marked old form is a warning.** The forms are
  `TimerEvent::scheduled_time`, `accuracy`, `timeline` and
  `scheduled_time_ns()` in core, and `start_control_plane()` without a
  time in avb. Each warning names what to use instead. The tree still
  builds: the toolchain files add
  `-Wno-error=deprecated-declarations` unless
  `ENABLE_DEPRECATIONS_AS_ERRORS` is ON.
- **A use of what the standard library deprecates is a warning too**,
  where it was an error, for the same reason. Set
  `ENABLE_DEPRECATIONS_AS_ERRORS=ON` to have it as before.
- **`-DENABLE_DEPRECATED_API=OFF` shows where a tree stands.** It
  builds without the old forms, as the next major release will.
- **A `switch` over `NetError` with no default needs a case** for
  `no_buffer_space`. Code that looked for `send_failed` after ENOBUFS
  now gets `no_buffer_space`.
- **`state_string()` of the four entities that run on two interfaces**
  is the entity's state and not interface 0's. On one interface the two
  are the same.
- **A tree with its own changes in `avb_entity_kit.cpp`** will meet
  conflicts where the kit attaches the transit time readers
  (`attach_transit_times()`) and where it feeds the talker's tu record.

## Public API changes

**Added:**

- core: `statusbar/status/statusbar_deprecated.hpp`
  (`STATUSBAR_DEPRECATED`, `STATUSBAR_HAS_DEPRECATED_API()`,
  `STATUSBAR_ALLOW_DEPRECATED_BEGIN` and `_END`); the build switches
  `ENABLE_DEPRECATED_API` and `ENABLE_DEPRECATIONS_AS_ERRORS`;
  `TimerEvent::scheduled`; `NetError::no_buffer_space`;
  `tc::timed_queue_reached()`, `tc::TxQueuePath`, `tc::TimedQueue`;
  `AnyEthernetPort::honours_launch_time()` and
  `untimed_frames_reach()`; the test port's `refuse_commits_with()`.
- avb: `AvbEntityHost::entity_state_string()`; the talker's tu calls
  that name an AVB interface; `PortRefusals::tx_commit_would_block` and
  `tx_commit_no_buffer_space`; `StreamPort::untimed_frames_reach()`;
  `EntityStates`, `entity_states_of()`, `for_each_state_change()` and
  `MainLoopResult::states`.

**Changed:**

- core: ENOBUFS from a raw socket send is `no_buffer_space`.
- avb: `state_string()` of the bridge, the tones entity, the audio
  entity and the tone generator is the entity's state.
  `print_entity_states()` takes an `EntityStates`.

**Marked as old forms, removed in the next major release:**

- core: `TimerEvent::scheduled_time`, `accuracy`, `timeline`,
  `scheduled_time_ns()`.
- avb: `AvbEntityHost::start_control_plane()` without a time.

**Removed:** nothing.

## Not changed, and known open

- **A gap as interface 0 comes back.** When interface 0's link returns,
  its clock steps the timeline a redundant pair is rendered on. A bench
  run counted 186 lane underruns at the two grandmaster changes on
  relink.
- **A redundant pair is merged by whole packets.** A merge sample by
  sample at the presentation time is not written.
- **GPTP_GM_CHANGED is counted for interface 0 only.** The kit has one
  set of AVB_INTERFACE counters.
- **Every interface's stream port opens on the one configured XDP
  queue.** There is no setting per interface.
- **The tools take only interface 0's link down** when they stop.
- **The launch-time queue warning was not seen on hardware.** Its
  parts are tested; no entity of ours was run on an interface with an
  offloaded etf on the stream's queue.
- **Nothing in avb uses the new time types yet**, as in 4.2.0.
- What 4.2.0 listed as open still is, except that the control plane
  start without a time is now marked.

## Packages beside the release

**linuxptp4avb 0.4.9**, **rtkernel** and **zephyr** are as they were in
4.2.0.

## Build, test and verify

- Every change landed through the CI branch flow, with the gates 4.2.0
  had: the unit tests under ASan and under the undefined behaviour
  sanitizer, the cross build, the arm64 build, and a build of ten
  zephyr apps for the NUCLEO-H753ZI.
- **The zephyr gate stopped one change.** The launch-time queue warning
  first called a core function that a build for driver ports does not
  compile, and the tones entity did not link. `3d9b853` is the repair,
  and the pair landed after it.
- **On arm64 Linux**, each change to an entity on two interfaces and
  each change to the stream port was built from clean three ways
  (plain, ASan, UBSan) with all of core's and avb's unit and functional
  tests passing.
- **Faults planted one at a time** each failed a test: three in the
  transit time readers and two in the triple buffer.
- **On two units at another site**, with tools built from `7b38faaa`:
  with the listener's interface 0 pulled for 25 s there was no lane
  underrun and the entity stayed Ready; its interface 1 inputs
  gained 2 on TIMESTAMP_UNCERTAIN where 4.2.0 gained 61.
- **Not tested:** no Linux node was updated to 4.2.1 before the
  release. The transit time readers and the runner's state lines ran
  in tests only, on no second network. The two-unit runs were made on
  `7b38faaa`, before the last four avb commits.

## Where the detail is

- `avb/docs/ENTITY_CONSTRUCTION_KIT.md`: an entity on two AVB
  interfaces.
- `core/docs/NET_MODULE.md`: the launch-time queue and a port that
  carries no time.
- `core/docs/REALTIME_MODULE.md`: the timer event.
- `RELEASE_4_2_0.md` and the earlier notes (this folder): the previous
  releases.
