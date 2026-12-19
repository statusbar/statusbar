<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.1.4

Released 2026-12-18. What the release contains, what a tree built on 4.1.3
must change, how it was built and tested, and what is not tested.

4.1.4 lets an entity keep what a controller saved in it across an update.

- **A derived model ID no longer follows the firmware version.** Every
  release from 4.0.0 to 4.1.3 gave every entity with a derived ID
  another model ID, and the entity then set its saved bindings, clock
  source and names aside.
- **State saved by 4.0.0 to 4.1.3 is taken as the model's own.** An
  update to 4.1.4 keeps it in force, with nothing to copy back.
- **State that still fits an edited model is carried over to it.** A
  build that changes a model no longer starts every kind of saved state
  afresh.

It also fixes the LTC generator's local time, which gave a millisecond
one short for about half of all whole-millisecond instants.

Every derived model ID changes once more with 4.1.4, and then stays
through releases that leave the model alone. A controller that keys
what it knows on the model ID reads each such entity's model again that
one time. An entity with a configured model ID is as it was.

An entity that ran 4.1.3 needs no change to its configuration. A tree
that builds against 4.1.3 compiles against 4.1.4 unless it calls
`settle_entity_state_for_model()`: see Public API changes.

## The tags

| Repository     | Tag(s)                      | Commit    | Previous          |
|----------------|-----------------------------|-----------|-------------------|
| core           | `4.1.4`                     | `5159a4d` | `1f71948` (4.1.3) |
| crypto         | `4.1.4`                     | `c8520d8` | `8365f43` (4.1.3) |
| audio          | `4.1.4`                     | `69988ab` | `012b088` (4.1.3) |
| avb            | `4.1.4`, `wireshark-v4.1.4` | `6f3ae19` | `77b5c3b` (4.1.3) |
| atdecc-control | `4.1.4`                     | `d26ec6c` | `f6b6f0b` (4.1.3) |
| umbrella       | `4.1.4`                     | its tag   | `48e7702` (4.1.3) |

The umbrella's commit is the one its tag `4.1.4` names: these notes are
in it and cannot give its hash.

## What changed

Each item names commits on main.

### core, crypto, atdecc-control (4.1.3 to 4.1.4, 1 commit each)

The version bump.

### audio (4.1.3 to 4.1.4, 2 commits including the version bump)

- **The millisecond of an LTC local time is not one short**
  (`69988ab2`). `local_time_from_epoch()` takes the millisecond from
  seconds in a double, which holds an instant of today to a quarter of
  a microsecond: .324 s arrived as .3239999 and came out as 323 ms. 496
  of the 1000 whole milliseconds of a second came out one short. The
  function rounds to the microsecond first.
- **The LTC playback tests are told the time** (same commit). Eight
  tests asked the system clock for now, and one of them failed a CI run
  of this release on the defect above, in a way no second run repeated.
  They are told a fixed instant through `local_time_info_at()`.

### avb (4.1.3 to 4.1.4, 5 commits including the version bump)

- **A derived model ID does not follow the firmware version**
  (`ae2d919b`). The ID is a hash of the model. A packaged model carries
  its package's version in the ENTITY descriptor's firmware_version,
  and that field was hashed with the rest, so the ID changed with every
  release. The field is now left out of the hash.
- **State saved under a model's earlier ID is the model's**
  (`4409b3d5`). The kit knows the IDs that 4.0.0, 4.1.0, 4.1.1, 4.1.2
  and 4.1.3 gave its model (`earlier_derived_entity_model_ids()`).
  Files saved under one of them, in the state directory or set aside in
  `model-<that ID>/`, are kept, and `model` is written with the ID of
  now. One status line says so.
- **A record of a model's descriptors** (`10227e3c`). The file
  `descriptors` in the state directory has one line for each descriptor
  of the model but the ENTITY, with a hash of its octets, the ATDECC
  version and the profile.
- **Saved state that still fits an edited model is kept** (`cdaf228f`).
  When the model changes and the new one has no files of its own, each
  kind of state is copied over if every descriptor it depends on reads
  the same in both models. Listener bindings depend on the
  STREAM_INPUTs, the clock source on the CLOCK_DOMAINs and
  CLOCK_SOURCEs, and so on; `docs/ENTITY_CONSTRUCTION_KIT.md` in avb
  has the table. User names are carried name by name: the group name
  always, an object's name when that object is unchanged. The files in
  `model-<the old ID>/` stay whole, so going back to the old build
  finds them as they were.

## Updating a node

- **From 4.0.0 to 4.1.3, with the model unchanged:** install and
  restart. The saved state stays in force.
- **A node whose state an earlier update set aside:** it keeps what was
  saved since that update, and the older files stay in `model-<ID>/`.
  4.1.4 takes such files back by itself only when the directory's own
  files belong to another model. To have the older state, copy it back
  by hand before the first start, as before.
- **An update that also edits the model:** a directory written by 4.1.3
  or earlier has no `descriptors` record, and nothing is carried over
  from files without one. Such an update sets the state aside as
  before, and what still fits can be copied back by hand. The record is
  written the first time 4.1.4 starts as the same model.

## Public API changes

**Added:**

- audio: `local_time_info_at()` in `ltc_playback.hpp`, the told form of
  `get_local_time_info()`.
- avb: `avb_entity_state_carry.hpp` (`ModelDescriptor`,
  `ModelDescriptors`, `descriptors_unchanged()`, `object_unchanged()`,
  `user_names_that_fit()`, `serialize_model_descriptors()`,
  `parse_model_descriptors()`, `ENTITY_STATE_KINDS_CARRIED_WHOLE`);
  in `avb_entity_identity.hpp`: `firmware_version_in()`,
  `model_hash()`, `derived_entity_model_id_of_hash()`,
  `earlier_derived_entity_model_ids()`,
  `RELEASES_OF_WHOLE_BLOB_MODEL_IDS`, `model_descriptors_of()`;
  in `avb_entity_state_dir.hpp`: `EntityStateOwner`,
  `ENTITY_STATE_DESCRIPTORS_FILE`, `EntityStateModel::under_earlier_id`
  and `EntityStateModel::carried_over`;
  `DescriptorStorage::for_every_descriptor()`.

**Changed:**

- avb: `settle_entity_state_for_model()` takes an `EntityStateOwner`
  (the model ID, its earlier IDs and its descriptors) where it took the
  model ID. `derived_entity_model_id()` gives another ID for the same
  model than 4.1.3 did.

**Removed:** nothing.

## Not changed, and known open

- What 4.1.3 listed as open still is.
- **Other unit tests still read a clock.** A run of every unit test with
  the clock calls recorded, on macOS and on arm64 Linux, found 44 test
  files that read a clock, sleep or wait on real time, and 14 in avb
  whose MRP timers are seeded from real randomness. Only the LTC tests
  are changed in this release.
- The rule for carrying state over holds between any two models, an
  edit of one or another kind of node: what is carried names
  descriptors that read the same in both.
- State that a release before 4.0.0 set aside, or that was saved under
  an ID no release gave, stays where it is.

## Packages beside the release

**linuxptp4avb 0.4.9**, **rtkernel** and **zephyr** are as they were in
4.1.3. The zephyr `tones_entity` firmware for the NUCLEO-H753ZI builds
against these tags unchanged.

## Build, test and verify

- Every change landed through the CI branch flow, with the gates of
  4.1.3.
- **An entity through three updates, in a container.** An audio entity
  started from the 4.1.3 packages and was given two names, a group
  name, a maximum transit time and a clock source over ATDECC. Started
  again from this code built as 4.1.4, all five were in force with
  nothing copied back. With one octet of STREAM_OUTPUT 0 edited in its
  model, the clock source, the input's name and the group name were
  carried over, and the output's name and transit time were not. Back
  on the unedited model, all five returned.
- **The IDs of the earlier releases** are pinned in a test, and the
  formula gives the model IDs two running nodes reported under 4.1.1
  and 4.1.3.
- Faults planted one at a time in the ID, the earlier IDs, the record
  and the carrying over (18) each failed a test.
- **Under ASan**, the entity's unit and functional tests pass on macOS,
  and the unit tests pass on arm64 Linux.
- **The LTC millisecond:** a test checks every whole millisecond of one
  second, and with the fix taken out it counts 496 wrong.
- **Not tested:** no node was updated to 4.1.4 before the release, so
  the update of a running node rests on the container run. Carrying
  state over between two different kinds of entity ran only in the unit
  tests.

## Where the detail is

- `avb/docs/ENTITY_CONSTRUCTION_KIT.md`: the state directory, the model
  ID, and the table of what is carried over and when.
- `avb/statusbar/avb_entity/avb_entity_state_carry.hpp` and
  `avb_entity_identity.hpp`: the record and the ID.
- `RELEASE_4_1_3.md` and the earlier notes (this folder): the previous
  releases.
