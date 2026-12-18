<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.1.2

Released 2026-12-18. What the release contains, what a tree built on 4.1.1
must change, how it was built and tested, and what is not tested.

4.1.2 brings MSRP closer to IEEE 802.1Q-2022 and fixes a set of smaller
faults found since 4.1.1.

- **MSRP runs no Periodic Transmission.** A settled end station no
  longer sends its declarations once a second; it answers LeaveAlls.
- **Our LeaveAll reaches every MSRP attribute type**, and an empty
  LeaveAll vector carries its FirstValue, so a bridge reads all of it.
- **MSRP keeps records for the talkers of its inputs**, so an input
  bound on a network with many streams still finds its talker.
- **MSRP and MVRP count the PDUs they cannot read whole.**
- **Fixes in the XDP path, the ptp4l client, READ_DESCRIPTOR of TIMING,
  the Wireshark dissectors on Wireshark 4.2, and the installed headers.**

An entity that ran 4.1.1 needs no change to its configuration. The
first start of an entity on the xdp backend after the upgrade replaces
its pinned XDP program once (see core). A tree that builds against 4.1.1
compiles against 4.1.2 unchanged: see Public API changes.

## The tags

| Repository     | Tag(s)                      | Commit    | Previous          |
|----------------|-----------------------------|-----------|-------------------|
| core           | `4.1.2`                     | `a847a95` | `03613b5` (4.1.1) |
| crypto         | `4.1.2`                     | `a291fbc` | `7fffcf8` (4.1.1) |
| audio          | `4.1.2`                     | `ec6bdc5` | `8fb3d54` (4.1.1) |
| avb            | `4.1.2`, `wireshark-v4.1.2` | `996951a` | `399117d` (4.1.1) |
| atdecc-control | `4.1.2`                     | `0d737dc` | `1021577` (4.1.1) |
| umbrella       | `4.1.2`                     | its tag   | `7a3ca31` (4.1.1) |

The umbrella's commit is the one its tag `4.1.2` names: these notes are
in it and cannot give its hash.

## What changed

Each item names commits on main.

### crypto, audio, atdecc-control (4.1.1 to 4.1.2, 1 commit each)

The version bump.

### core (4.1.1 to 4.1.2, 12 commits including the version bump)

- **The XDP TCAM holds 32 rules** (`38b1a0c`), up from 16, so a host
  receiving 16 multicast groups, tagged and untagged, fits. The rules
  map grows, so the first start after the upgrade replaces a pinned
  program.
- **The TCAM scan stops at the first vacant slot** (`ea9d72f`), as its
  ABI header says. A frame costs the active rules, and a rule left after
  a hole no longer matches.
- **AnyEthernetPort's xdp backend takes a pin path** (`8a53cc9`):
  `AnyEthernetPortConfig::xdp_pin_path`. With one, a restart adopts the
  program still attached and does not reset igb or igc adapters.
- **Seqpacket reads report truncation and skip empty messages**
  (`39ddd96`). A long message is refused with `NetError::buffer_full`
  instead of being cut, and an empty one no longer reads as EOF.
- **libc++'s `format_to` overflow is patched in a build-tree overlay**
  (`34e441f`, `72115dc`) for libc++ 20 to 22, including a compiler from
  Xcode's toolchain directory.
- **An ASan fuzzing build instruments the libraries too** (`4517e5f`),
  and a new fuzzer reads the RX flow rule decoder (`9e1a3b3`). The tc
  and VLAN fuzzers lost a platform test that never mattered (`8b623b5`).
- Tests of XdpContext's multicast joins (`459bb8d`); launch time comments
  name the port's launch clock (`ca7648a`).

### avb (4.1.1 to 4.1.2, 26 commits including the version bump)

MSRP and MVRP:

- **MSRP runs no Periodic Transmission** (`2a5cfd2c`). IEEE 802.1Q-2022
  5.4.4 f) and 5.18.3 c) leave it out of MSRP, and the AVnu MRP
  end-station test MRP.End.c.10.5.1 checks it. MVRP keeps its periodic
  transmissions.
- **A LeaveAll of ours reaches every MSRP attribute type** (`9d0a5fc2`).
  A received LeaveAll applies to its message's type only (10.8.2.6), and
  ours rode one type of four.
- **MSRP's empty LeaveAll vector carries its FirstValue** (`81e6378f`),
  as 10.8.2.8 f) has it. A peer that reads it, as our own receiver does,
  found the PDU cut short.
- **A held Talker value is declared when its hold ends** (`10efedad`),
  even when only the peer sends LeaveAlls.
- **MSRP keeps records for the talkers of its inputs** (`09e1e3da`):
  `follow_talker()`, `MsrpHandler::keep_input_records()`. An input
  attached before its talker, on a network that had filled the table,
  never became Ready.
- **An Lv for another destination or VLAN leaves a Talker alone**
  (`ad3dfe73`).
- **MSRP and MVRP count the PDUs they cannot read whole** (`7d4f71c7`):
  `malformed_pdu_count()`. Every test that passes PDUs between two of
  ours expects it to stay at zero.
- Tests of the MRP timers (`4e365cfa`).
- **An MVRP VLAN that a peer withdraws is reported to have left once**
  (`9396b7f8`), when its leavetimer ends. The Registrar told of the
  leave on the Lv as well, which IEEE 802.1Q-2022 Table 10-4 does not
  do: rLv! only starts the leavetimer. A peer's Lv no longer counts in
  MSRP's Domain check either. A test checks that MSRP's start leaves
  no periodictimer running (`996951ad`).

Other:

- **READ_DESCRIPTOR of TIMING carries its ptp_instances** (`235efe42`,
  `8b1e5e80`). A controller refused the answer for its size.
- **A restarted ptp4l keeps nothing of the old instance** (`7a02e7d5`).
- **PtpTimer keeps its wake headroom** (`02819fce`): `wake_headroom()`,
  `reset_stats()`, `duration` and `skipped_counts` filled in, and named
  threads.
- **A told stack's interface is told again after a restart**
  (`8d234178`), and the I/O tools log a grandmaster's loss with its
  reason (`5c6d4439`).
- **A Milan output with no MAAP block marks no address valid**
  (`d87cdeef`), as Milan v1.3 Table 5.9 allows.
- **An IDENTIFY control has no signal** (`f54dbf5a`): the JSON reader
  and flatten refuse one that has.
- **Every chosen header is installed** (`f7907c30`). Nothing that
  included the kit compiled against an installed 4.1.0 or 4.1.1.
- **The Wireshark dissectors load on Lua 5.2** (`396dc06e`), so on
  Wireshark before 4.4.
- AAF and AM824 scratch is zeroed only where it is read (`8f0d0970`);
  tests of the AAF ut bit (`a035e53e`) and of a JDKS log message
  (`4061e51f`); clause numbers corrected in comments (`a57ecd4b`).

## Public API changes

**Added:**

- core: `AnyEthernetPortConfig::xdp_pin_path`.
- avb: `malformed_pdu_count()` on `MsrpParticipantT`, `MvrpParticipant`,
  `MsrpHandler` and `MvrpHandler`; `follow_talker()`,
  `unfollow_talker()` and `set_followed_talker_records()` on
  `MsrpParticipantT`; `keep_input_records()` on `MsrpHandler`;
  `wake_headroom()`, `reset_stats()` and `set_thread_name()` on
  `PtpTimer`.

**Changed:** `net::tcam_default_capacity` and `TCAM_MAX_RULES` are 32.
An `MvrpParticipant` observer's `on_vlan_leave` is called once for a
VLAN a peer withdraws, when the leavetimer ends, and no longer also
when the Lv arrives.

Nothing is removed.

## Not changed, and known open

- What 4.1.1 listed as open still is.
- Nothing of 4.1.2 was deployed to a running site before the release.

## Packages beside the release

**linuxptp4avb 0.4.9**, **rtkernel** and **zephyr** are as they were in
4.1.1.

## Build, test and verify

- Every change landed through the CI branch flow, with the gates of
  4.1.1.
- **The MSRP changes on two Raspberry Pi 5s through an AVB switch.** One
  entity sent a stream to the other for 180 s with 4.1.1 and again with
  the new build. Both streams ran without a sequence break. Each Pi sent
  about 210 MSRP PDUs with 4.1.1 and 35 with the new build, one per
  LeaveAll period once settled. Our LeaveAll covered all four attribute
  types, as the switch's own did. The switch read every PDU and declared
  the same in both runs.
- The new RX flow rule fuzzer ran 121 s under ASan on Linux with no
  finding, and a fault planted in its check aborted it.
- The MVRP leave fix was tested in the unit tests, where putting the
  old behaviour back fails five of them. It was not run on the Pis.

## Where the detail is

- `avb/docs/MRP_STATE_MACHINES.md` and the participant headers in
  `avb/statusbar/srp`: MSRP and MVRP.
- `core/docs/NET_MODULE.md` and `core/docs/history/XDP_TCAM.md`: the XDP
  path.
- `avb/docs/LINUXPTP.md`: the ptp4l client.
- `RELEASE_4_1_1.md` and the earlier notes (this folder): the previous
  releases.
