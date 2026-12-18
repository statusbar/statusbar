<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.1.3

Released 2026-12-18. What the release contains, what a tree built on 4.1.2
must change, how it was built and tested, and what is not tested.

4.1.3 gives MSRP and MVRP one reader and one writer for their PDUs, and
fixes what reading them against IEEE 802.1Q-2022 clause 10.8 found.

- **One MRPDU reader and one MRPDU writer**, used by MSRP, MVRP, their
  text formatters and their tests. The two protocols differ in a table.
- **A PDU of a higher ProtocolVersion is read.** 4.1.2 dropped every
  PDU whose version was not 0, so it registered nothing from a bridge
  that sends MSRP version 1.
- **An MVRP vector whose VLAN numbers pass 4094 is refused.** 4.1.2
  wrapped the number and registered a VLAN nobody declared.
- **A received VLAN 0 is the port's own VLAN, or nothing.** 4.1.2
  registered VLAN 0.
- **The unused places of a vector's last event octet are sent as 0**,
  as the standard has it. This changes octets on the wire.

An entity that ran 4.1.2 needs no change to its configuration. A tree
that builds against 4.1.2 compiles against 4.1.3 unless it used the
names under Removed: see Public API changes.

## The tags

| Repository     | Tag(s)                      | Commit    | Previous          |
|----------------|-----------------------------|-----------|-------------------|
| core           | `4.1.3`                     | `1f71948` | `a847a95` (4.1.2) |
| crypto         | `4.1.3`                     | `8365f43` | `a291fbc` (4.1.2) |
| audio          | `4.1.3`                     | `012b088` | `ec6bdc5` (4.1.2) |
| avb            | `4.1.3`, `wireshark-v4.1.3` | `77b5c3b` | `996951a` (4.1.2) |
| atdecc-control | `4.1.3`                     | `f6b6f0b` | `0d737dc` (4.1.2) |
| umbrella       | `4.1.3`                     | its tag   | `e4e9084` (4.1.2) |

The umbrella's commit is the one its tag `4.1.3` names: these notes are
in it and cannot give its hash.

## What changed

Each item names commits on main.

### core, crypto, audio (4.1.2 to 4.1.3, 1 commit each)

The version bump.

### atdecc-control (4.1.2 to 4.1.3, 2 commits including the version bump)

- **The Containerfiles match the other packages** (`496b256`). The
  package was built against older kernel headers than the core package
  it uses, and every build made the shared builder image twice.

### avb (4.1.2 to 4.1.3, 16 commits including the version bump)

One reader and one writer:

- **One MRPDU reader** (`11ed945c`): `mrp::read_pdu()` in
  `srp_mrp_pdu_reader.hpp`. It walks the Messages and vectors of a PDU
  and hands each to a visitor. A `PduFormat` table says how long each
  attribute type's FirstValue is and which types carry FourPackedEvents
  or an AttributeListLength. MSRP (`ac556880`), MVRP (`306833cd`) and
  the tests (`96440ee9`) read with it.
- **One MRPDU writer** (`b1f0ae2d`): `mrp::write_pdu()` in
  `srp_mrp_pdu_writer.hpp`, from the same table. The writer puts in the
  version, the EndMarks and the list length, and a Message goes in
  whole or not at all. MSRP (`c149678f`), MVRP (`b039b6d4`) and the
  MSRP tests (`207ec5b4`) write with it. The PDUs of a seeded run of
  both participants, 12,423 of MSRP and 16,843 of MVRP, are the same
  octets before and after.
- **The text formatters read with the reader** (`e005d6fa`), so
  `format_msrp()` and `format_mvrp()` show what a participant reads and
  say where a PDU goes invalid. The events of a vector with more than
  three values were printed with a comma missing between octets; they
  are separated now.
- **MSRP and MVRP are fuzzed through their public API** (`caccf390`):
  two fuzzers and a seeded unit test call every public function in an
  order the input chooses, with PDUs passed between two participants.

What the participants send:

- **The unused places of a vector's last event octet are 0**
  (`4a5bfa0b`), as IEEE 802.1Q-2022 10.8.2.10.1 has it. 4.1.2 sent the
  Mt event there. Every vector whose value count is not a multiple of
  three changes, so every MVRP vector does. A receiver reads only as
  many events as NumberOfValues says, as ours always has.

What the participants read:

- **A PDU of a higher ProtocolVersion is read as ours** (`d1a7224e`),
  as 10.8.3.5 b) asks. MSRP of IEEE 802.1Q-2022 is version 1 and sends
  it to every neighbour (35.1). An MSRP Message of a type that version
  0 lacks is passed over by its length. We still send version 0.
- **An MVRP vector whose VIDs pass 4094 is invalid** (`8816a450`).
  11.2.3.1.7 limits the values to 0 through 4094. 4.1.2 added a value's
  index to the FirstValue and kept 12 bits: ten values from VID 4090
  registered VID 3. Nothing of such a vector is taken now, and the PDU
  counts as malformed.
- **A received VID 0 names the PVID of the port, or nothing**
  (`3e8bd67e`), as 11.2.3.1.7 asks. `MvrpConfig::pvid` tells a
  participant its PVID. With none, a received 0 is passed by. Nothing
  of ours sets a PVID yet.
- **The end of a PDU is read as 10.8 has it** (`94e79cc2`). The end of
  the PDU still counts as an EndMark (10.8.1.2 f). One octet left over
  now counts as malformed. An MSRP attribute list that ends where the
  PDU does needs no EndMark of its own.

## Public API changes

**Added:**

- avb: `srp_mrp_pdu_reader.hpp` (`mrp::read_pdu()`, `mrp::PduFormat`,
  `mrp::PduVector`, `mrp::PduRead`, `mrp::value_at()`);
  `srp_mrp_pdu_writer.hpp` (`mrp::write_pdu()`, `mrp::PduWriter`,
  `mrp::PduMessageWriter`); `mrp::format_mrpdu()`;
  `msrp::PDU_FORMAT` and `mvrp::PDU_FORMAT`; `mvrp::MAX_VID`;
  `MvrpConfig::pvid`; `srp_mrp_api_drive.hpp`.

**Changed:** an `MvrpParticipant` no longer registers VLAN 0, and its
observers are not told of it. `malformed_pdu_count()` of MSRP and MVRP
counts a PDU with one octet left over, and no longer leaves out PDUs of
another ProtocolVersion.

**Removed:**

- avb: `format_msrp_vector()` and `format_mvrp_vector()`; use
  `format_msrp()`, `format_mvrp()` or `mrp::format_mrpdu()`.
  `format_mrp_events()` takes a `PduVector`. The free functions
  `append_u8()` and `append_be16()` of `srp_mvrp_participant.hpp`.

## Not changed, and known open

- What 4.1.2 listed as open still is.
- An unknown event in a PDU of a higher ProtocolVersion ends the
  reading of that PDU, as Milan v1.3 4.2.7.1.2 asks. 10.8.3.5 c) 2)
  discards only its vector.
- An MVRP Message of an unknown attribute type that holds vectors
  counts as malformed.
- Nothing of 4.1.3 was deployed to a running site before the release.

## Packages beside the release

**linuxptp4avb 0.4.9**, **rtkernel** and **zephyr** are as they were in
4.1.2.

## Build, test and verify

- Every change landed through the CI branch flow, with the gates of
  4.1.2. The arm64 packages are now built on an arm64 machine, with
  the emulated build as the fallback.
- **The new padding on two Raspberry Pi 5s through an AVB switch.** One
  entity sent a stream to the other for 180 s with 4.1.1 and again with
  the new build. Both streams ran without a sequence break, the
  listener stayed locked, and the switch made the same 18 declarations
  in both runs. The switch fills the unused places with 0 itself.
- **The reader over captured traffic.** All 3,292 MSRP and MVRP PDUs of
  eight captures from that pair, ours and the switch's, read whole with
  none malformed.
- **Under ASan on arm64 Linux**, the SRP tests pass and the two API
  fuzzers ran 120 s each on the writer, on the padding change, on the
  reader fixes and on the VID 0 change, with no finding.
- Faults planted one at a time in the writer (7), the reader and
  formatters (11) and the VID 0 change (2) each failed a test.
- **Not tested:** no bridge we have sends ProtocolVersion 1, so reading
  it rests on the standard's text and the unit tests. The VID range and
  VID 0 changes were tested in the unit tests and the fuzzers, and not
  on a network.

## Where the detail is

- `avb/statusbar/srp/srp_mrp_pdu_reader.hpp` and
  `srp_mrp_pdu_writer.hpp`: the reader and the writer, with the clauses
  they follow.
- `avb/docs/MRP_STATE_MACHINES.md` and the participant headers in
  `avb/statusbar/srp`: MSRP and MVRP.
- `RELEASE_4_1_2.md` and the earlier notes (this folder): the previous
  releases.
