<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.1.1

Released 2026-12-15. What the release contains, what a tree built on 4.1.0
must change, how it was built and tested, and what is not tested.

4.1.1 adds a 48 kHz bridge from AM824 to AAF, a way to pick a device's
clock source on the web page, and a Raspberry Pi image made to be given
to someone else.

- **A new entity kind, `am824-to-aaf-48k`.** Two AM824 inputs of eight
  channels each go out on two AAF outputs, with CRF in and out: 16
  channels at 48 kHz, for AM824 devices that feed Milan ones.
- **The clock source on the web page.** Each entity has a "Clock source"
  row that shows the source in force and sets another.
- **Wi-Fi and a template in the Pi image.** An image can join a Wi-Fi
  network at first boot. A template image has no user, key or network in
  it, and says on its boot partition what to fill in.
- **Two fixes.** A model with a clock source at more than one AM824
  input now follows the one that is picked. `--mac-model` builds an
  image again.

An entity that ran 4.1.0 needs no change to its configuration. A tree
that uses the class `AvbEntityAm824AafBridge` does: see Public API
changes.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `4.1.1`                       | `03613b5` | `0642007` (4.1.0) |
| crypto           | `4.1.1`                       | `7fffcf8` | `44dd70b` (4.1.0) |
| audio            | `4.1.1`                       | `8fb3d54` | `978583a` (4.1.0) |
| avb              | `4.1.1`, `wireshark-v4.1.1`   | `399117d` | `43ab17c` (4.1.0) |
| atdecc-control   | `4.1.1`                       | `1021577` | `0b26265` (4.1.0) |
| umbrella         | `4.1.1`                       | its tag   | `7c8d795` (4.1.0) |

The umbrella's commit is the one its tag `4.1.1` names: these notes are
in it and cannot give its hash.

## What changed

Each item names commits on main.

### core, crypto, audio (4.1.0 to 4.1.1, 1 commit each)

The version bump.

### avb (4.1.0 to 4.1.1, 3 commits including the version bump)

- **Every AM824 input's clock source is followed** (`f6b3c07f`). A model
  may list an `INPUT_STREAM` clock source at several AM824 inputs. The
  kit followed the first one only. It accepted a `SET_CLOCK_SOURCE` to
  another and then ran on at the local rate.
- **The 48 kHz bridge** (`c63c678a`). The model is
  `examples/am824-to-aaf-48k.json`, and the kind is selected with
  `sudo statusbar-avb-entity set am824-to-aaf-48k`. Its clock sources are
  Local, each AM824 input and the CRF input. The first AM824 input is the
  default.
  - It does not resample. Both AM824 talkers must run from one clock;
    otherwise the second one's audio slips now and then, and the bridge
    counts each slip.
  - Its AM824 input ports have static audio maps, for controllers that
    send only to such ports.
- **The bridge takes its routes and its rate from the model**, up to
  four routes in all. The 96 kHz bridge models run as before.

### atdecc-control (4.1.0 to 4.1.1, 2 commits including the version bump)

- **The clock source on the web page** (`458559b`). The row is a menu
  where a device has several sources, and plain text where it has one. It
  follows a change made by another controller. When a device refuses a
  change, the page says so and shows the source still in force. The
  WebSocket messages are `clock` and `set_clock`; see `docs/DESIGN.md`.

### umbrella

- **Wi-Fi in the Pi image** (`90676ef`): `--wifi-ssid`, `--wifi-country`
  and `--wifi-password-file`. SSH and the web page then answer over
  Wi-Fi. gPTP, the streams and ATDECC stay on eth0.
- **A template image** (`90676ef`, `854cf52`): `--template`. SSH takes
  keys only, and no account has a password. `README.txt` on the boot
  partition says how to set the card up and, for the 48 kHz bridge, which
  streams to connect.
- **The image keeps nothing of the machine that built it** (`b1014d4`).
  The name of the builder's network stayed in the free space of an image
  made with an earlier version. Build again any image you mean to pass
  on.
- **`--mac-model` works again** (`6749e10`). Since 4.1.0 the bridge
  derives its model ID from its model, and the image build still looked
  for the old fixed one.

## Public API changes

**Removed** from `AvbEntityAm824AafBridge`, with what to use instead:

- `SAMPLE_RATE`: `sample_rate()`, the model's rate.
- `am824_to_aaf()` and `aaf_to_am824()`: `lane(i)`, the lane of route `i`
  in `routes()`. It is a null pointer past the last route.

**Changed:** in that class's `Streams`, an index is `NO_STREAM` where the
model has no such stream.

**Added:** `routes()`, `lane(i)`, `out_frames(i)` and `sample_rate()` on
the same class; `is_am824_clock_source(index)` and
`stream_recovery(index)` on `AvbEntityKit`.

## Not changed, and known open

- What 4.1.0 listed as open still is.
- The 48 kHz bridge has not been run with an AM824 interface or a Milan
  device from another maker, other than a Mac.
- When a stream to the bridge is disconnected, about 10 ms of underruns
  are counted as slips.

## Packages beside the release

**linuxptp4avb 0.4.9**, **rtkernel** and **zephyr** are as they were in
4.1.0.

## Build, test and verify

- Every change to the packages landed through the CI branch flow, with
  the gates of 4.1.0. The Pi image's scripts are outside CI.
- **The 48 kHz bridge on a Raspberry Pi 5**, cabled to a Mac. The Mac
  sent 16 channels as AM824 and recorded the AAF that came back. One
  recording of 400 seconds and two of 60 had no break, the latter two
  with the clock on AM824 input 1 and on input 2. In one other run the
  bridge slipped twice, when its timer woke late. That did not happen
  again in over 20 minutes, with the network loaded, and its cause is not
  known.
- **The clock source menu** was used in a browser against that bridge,
  and another controller read the change back.
- **The images** were booted in a container, where every check passed.

## Where the detail is

- `avb/docs/TOOLS.md`: the tools' options and the packaged kinds.
- `avb/docs/ENTITY_CONSTRUCTION_KIT.md`: the kit and the bridge's routes.
- `atdecc-control/docs/DESIGN.md`: the web page's messages.
- `pi5-image/README.md`: the image, its options and the template.
- `RELEASE_4_1_0.md` and the earlier notes (this folder): the previous
  releases.
