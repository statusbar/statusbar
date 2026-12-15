<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# How to make a new AVB entity

## Summary

- An entity is a JSON model plus a program. The JSON says what a controller
  sees: streams, formats, rates, clocks and controls. The program is one of
  avb's entity tools on Linux, or an application you write on the entity kit.
- The steps:
  1. Copy an example model from `avb/examples/` and edit it.
  2. Check it with `verify_models.py` and `validate_schema.py`.
  3. Compile it to a binary blob with `aemxml_tool.py json2bin`.
  4. Run it with an existing entity tool, or build your own program.
  5. Deploy it: a package and a service on Linux or a Raspberry Pi 5, or an
     image flashed to a Zephyr board.
  6. Check it with a controller.
- You only write code when the entity has to do something new with audio.
  The kit binds every feature the model declares and ignores the rest, so a
  new model alone changes the streams, rates and controls.
- Every command below was run while this page was written. The ones that
  could not be run are marked.

This page walks through the steps in order. The deeper references are:

- [avb/examples/README.md](../avb/examples/README.md): every field of a model;
- [avb/docs/ENTITY_CONSTRUCTION_KIT.md](../avb/docs/ENTITY_CONSTRUCTION_KIT.md):
  what the kit does;
- [avb/docs/TOOLS.md](../avb/docs/TOOLS.md): every tool and its options.

## 1. Write the model in JSON

The models live in `avb/examples/`. Start from the one closest to what you
want:

| Model | What it is |
|---|---|
| `audio-aaf.json` | Milan audio entity, 96 kHz: an AAF and a CRF stream each way |
| `audio-tones-aaf.json` | the same with eight tones, each with frequency, gain and mute controls |
| `audio-tones-aaf-48k.json` | the tones model at 48 kHz, for a board that has no time for 96 kHz |
| `audio-tones-aaf-48k-mac.json` | the same with one AAF input, its channels mapped statically as a Mac needs them; the NUCLEO board's default |
| `tone-aaf-crf.json` | a talker only: AAF and CRF out |
| `crf-generator.json` | a media clock reference: one CRF stream out |

Copy one under a new name in the same directory. The checks in step 2 look
there:

```sh
cd avb
cp examples/audio-tones-aaf-48k.json examples/my-tones-48k.json
```

Then edit it. The fields that matter most:

- **`entity.model` and `entity.vendor`**: the names a controller shows.
- **`entity.talker.stream_sources` and `entity.listener.stream_sinks`**: the
  number of stream outputs and inputs. They must match the lists below.
- **`configurations[0].streams_in` and `streams_out`**: one entry per stream.
  Each has a `format` (`type` AAF or CRF, `rate`, `channels`, `depth`) and,
  for an input, the `formats` it accepts. `"up_to": true` lists 1, 2, 4, 6
  and 8 channels, as Milan wants.
- **`audio_units[0].rates` and its `input_ports` and `output_ports`**: the
  sample rates and the clusters. Milan wants one channel per cluster, and no
  `maps` on an input port.
- **`clock_sources` and `clock_domains`**: where the media clock comes from.
  An `INPUT_STREAM` source points at a stream input by its index
  (`location_index`).
- **`controls` and `control_blocks`**: the knobs a controller can turn, keyed
  by `symbol`. The kit binds code to a control by its symbol (step 4).
- **`avb_interfaces`**: one per network port, with `GPTP_SUPPORTED` and
  `SRP_SUPPORTED`.

The indexes chain together. When you remove a stream, fix everything that
counted it. For example, removing the 48 kHz model's second AAF input (the
one with static mappings) takes four edits:

1. Delete `streams_in[1]`.
2. Delete the audio unit's `input_ports[1]`.
3. Point the CRF clock source at stream input 1 instead of 2
   (`clock_sources[1].location_index`).
4. Set `listener.stream_sinks` to 2.

Two IDs are not in the model:

- **Entity ID:** made from the network port's MAC address when the program
  starts, so two boards running one model never collide.
- **Entity model ID:** derived from a hash of the compiled blob, the ATDECC
  version and the Milan profile. A change to the model gives a new ID, and a
  controller then reads the model again. To keep one ID, set
  `--entity.model_id`, or `[entity] model_id` in the tool's TOML file.
  The JSON model cannot carry it: json2bin refuses a model with
  `entity.model_id`.

The `firmware` field holds `${version}`, which the compiler fills in (step 3).

## 2. Check the model

Two scripts check every model in `examples/`:

```sh
python3 examples/verify_models.py     # compiles each model and applies the Milan rules
python3 examples/validate_schema.py   # checks each against the JSON schema (needs python3-jsonschema)
```

`verify_models.py` exits non-zero and prints `FAILED` and the rule for a
model that breaks one, for example:

```
my-tones-48k   FAILED: not a Milan model: STREAM_PORT_INPUT 1 of AUDIO_UNIT 'AudioUnit' has 1 AUDIO_MAP; ...
```

That one came from copying the 48 kHz model and keeping its static-mapping
input. That input is allowed only for models named in `STATIC_INPUT_MODELS`
in the script. Remove the input (step 1), or add your model's name there if
you mean it.

Editors with JSON Schema support complete and check fields as you type: each
model's `"$schema"` line points at
`standards/ieee1722.1-schema/atdecc_aem.schema.json`.

## 3. Compile it to a blob

```sh
python3 python/aemxml/aemxml_tool.py json2bin examples/my-tones-48k.json my_tones_48k.bin --set version=4.1.0
# Wrote 11459 bytes (76 descriptors, 40 symbols) to my_tones_48k.bin
```

The blob is the model as an entity serves it: every descriptor in IEEE
1722.1 byte order, plus a table of symbols. The program reads it at start,
from a file on Linux or from flash on a board. An installed system has the
same tool as `statusbar-aemxml`.

Look inside it in two ways:

```sh
python3 python/aemxml/aemxml_tool.py dump my_tones_48k.bin    # the Python reader
statusbar-descriptor-storage my_tones_48k.bin                 # the C++ reader the entities use
```

The two readers should list the same descriptors with the same sizes.
`descriptor_storage_cross_check.py` compares them for you:

```sh
python3 python/aemxml/descriptor_storage_cross_check.py \
    --tool "$(command -v statusbar-descriptor-storage)" \
    --set version=4.1.0 examples/my-tones-48k.json
```

To hand the model to another controller, convert it to AEMXML:

```sh
python3 python/aemxml/aemxml_tool.py json2xml examples/my-tones-48k.json my_tones_48k.aemxml --set version=4.1.0
```

AEMXML carries no control values: a control's minimum, maximum, step,
default and unit are lost. `aemxml_tool.py validate` checks an AEMXML file
against the XSD and needs the `lxml` Python package. Without it, it says so
in one line and exits with status 2.

**Versioning.** `--set version=` stamps the `firmware` field. The package
build stamps the package version. A different version gives a different
blob, and so a different derived model ID. The ENTITY descriptor a running
entity serves reports the program's own build version as its firmware,
whatever the blob holds.

**Models that ship.** avb's build compiles the shipped models itself
(`avb/statusbar/tools/CMakeLists.txt`, one `_statusbar_avb_entity_blob()`
call each) and installs them under `/usr/local/share/statusbar-avb/`. The
tests also keep a compiled copy of each in
`avb/statusbar/avb_entity/testdata/`. To ship a new model, add both: its
call in that CMake file, and its testdata blob. The testdata README has the
loop that writes the blobs again after a model changes.

## 4. The program

### Without new code

The kit treats the code as a menu and the model as the order. Every feature
the code offers is registered by name or index. A feature the model does not
declare stays unbound and does nothing. So an existing entity program runs a
new model as long as the model asks only for features that program has:

| Program | Runs |
|---|---|
| `statusbar-avb-tones` | the tones entity: one tone per output channel, set by the model's tone controls; its AAF inputs mixed into them |
| `statusbar-avb-audio-io` | the audio entity: AAF and AM824 in and out, with audio to and from the host |
| `statusbar-avb-tone-generator` | a talker of sine tones |
| `statusbar-avb-am824-aaf-bridge` | AM824 to AAF and back |

Run the tones entity with the new model on Linux:

```sh
sudo statusbar-avb-tones --interface=eth0 --descriptor-storage=my_tones_48k.bin --entity.milan=true
```

- **Privileges:** the program needs `CAP_NET_RAW` and `CAP_NET_ADMIN`, plus
  `CAP_SYS_NICE` for its real-time threads. The package grants all of them,
  so an installed copy runs without `sudo`. A copy from a build tree needs
  `sudo` or `setcap`.
- **Time:** gPTP comes from `ptp4l` on the same interface. See
  [avb/docs/LINUXPTP.md](../avb/docs/LINUXPTP.md) and the `linuxptp4avb`
  repository for the configuration. Without a hardware clock, add
  `--ptp.driver=system` to run on the system clock. That is enough to check a
  model, but not for audio.
- **Options:** `--help` lists every option. Each one can also be set in the
  tool's TOML file (`--config-load=`).
- **macOS:** the entity programs build only on Linux. A macOS build has the
  libraries, the tests and the model tools.

### With new code

Write a program when the entity needs audio behaviour that no tool has, such
as a new source or sink, or a new control that does something.

- **The smallest real example** is
  `avb/statusbar/avb_entity/avb_entity_tones_tool.cpp` (about 300 lines). It
  reads its options and loads the blob. Then it creates the entity
  (`AvbEntityTones::create(config)`), starts it on a reactor, sets up PTP and
  runs the shared main loop (`run_entity_main_loop()` in
  `avb_entity_runner.hpp`).
- **The entity** is `avb_entity_tones.cpp`, about 180 lines. It builds an
  `AvbEntityKit` from the model's plan (`plan_audio_io()`), which owns the
  control plane, the stream paths, the clock sources and the saved state.
  The entity keeps only its audio.

The kit's hooks, all keyed by what the model declares:

- **A control:** `kit.on_control_symbol(code, fn)` binds code to a control by
  its symbol. A control with no handler is still served, stored and clamped
  from its own descriptor. See `avb_entity_tone_set.cpp` for the tone
  controls.
- **A stream input's audio:** `kit.listener()->set_consume_timed(index, fn)`
  hands you each channel's samples with their presentation time. That is how
  the tones entity mixes its inputs (`connect_input_mix()`).
- **A stream output's audio:** the entity's `process_audio()` fills each
  talker packet on the media thread and calls the talker's
  `transmit_if_due()`.
- **A clock source:** `run_clock_source(symbol)`.

Code that runs on the media thread or the receive thread must not allocate.
Those hooks are `inplace_function`s.

### Platform choices

A CMake option picks how the kit does each platform-dependent job, without
`#ifdef`s in shared code. The defaults suit Linux. A small board turns the
host features off:

| Option | Choices | What it decides |
|---|---|---|
| `STATUSBAR_GPTP_SOURCE` | `ptp4l`, `told` | gPTP facts from `ptp4l`, or told by a gPTP stack in the same program |
| `STATUSBAR_STATE_STORE` | `files`, `none` | whether bindings, names and the clock source are saved across a restart |
| `STATUSBAR_HOST_SENSORS` | `procfs`, `none` | whether the temperature and CPU readings are read |
| `STATUSBAR_IDENTIFY_LED` | `sysfs`, `none` | whether IDENTIFY blinks an LED |
| `STATUSBAR_STREAM_MARGIN` | `stats`, `counts` | full statistics of stream margins, or two counters |
| `STATUSBAR_COUNTER_BITS` | `64`, `32` | the width of event counters; 32 where 64-bit atomics are slow |

Core's choices (the clock, the network backend, the critical section and the
others) are in [core/docs/PLATFORM_CHOICES.md](../core/docs/PLATFORM_CHOICES.md).

### Build and test

From the top of the umbrella:

```sh
./scripts/local-build.sh                                  # build everything and run every test, into ./build
STATUSBAR_SKIP_FUNCTIONAL_TESTS=1 ./scripts/local-build.sh   # unit tests only
```

A new entity class gets unit tests that run on synthetic time, beside the
tones entity's (`avb_entity_tones_test.cpp`). A test that needs real sockets
is a functional test, in its own binary with the `functional` label.

To see how much memory an entity built from a model will take, by part:

```sh
build/avb/statusbar/avb_entity/statusbar-avb-memory-map my_tones_48k.bin --entity=tones
```

## 5. Deploy

### Linux and the Raspberry Pi 5

Build the packages from the top of the umbrella:

```sh
./scripts/container-build.sh          # every package's .deb, into deb-output/
./scripts/container-build-cross.sh    # arm64 .debs for a Pi 5, no tests
```

An installed system runs one entity at a time, through
`statusbar-avb-node.service`. Choose the kind:

```sh
statusbar-avb-entity list          # the kinds; * marks the one running
sudo statusbar-avb-entity set tones
```

To run your model with an existing kind:

1. Copy the blob to the machine, for example to
   `/usr/local/share/statusbar-avb/my_tones_48k.bin`.
2. Point that kind's configuration file at it. For the tones kind, that is
   `descriptor-storage = ".../my_tones_48k.bin"` in
   `/etc/statusbar-avb/tones.toml`.
3. Restart the service: `sudo systemctl restart statusbar-avb-node`.

The configuration files are package conffiles, so an upgrade keeps your
edits.

A new kind takes one line in `avb/packaging/share/entities.list` and its own
TOML file in `avb/packaging/etc/`.

To make a Pi 5 card that boots into an entity:

```sh
./scripts/build-pi5-image.sh --entity tones --user admin --ssh-key ~/.ssh/id_ed25519.pub
pi5-image/boot-test.sh image-output/statusbar-pi5-<version>-<UTC time>.img.xz
```

Always run `boot-test.sh` before you write a card. It boots the image's root
filesystem in `systemd-nspawn` and checks its first boot: no ordering cycle,
cloud-init, the link-local addresses and the web control surface. gPTP and
the entity are masked there, since a container has no AVB network, so the
entity itself is checked on the card (step 6).
[pi5-image/README.md](../pi5-image/README.md) has every option.

### A Zephyr board (NUCLEO-H753ZI)

The board runs the same tones entity, built for Zephyr by
`zephyr/examples/apps/tones_entity`.

- The app drives the Ethernet MAC from its own loop, with Zephyr's
  networking turned off (`CONFIG_NETWORKING=n` in its `prj.conf`).
- The model is linked into flash. `APP_MODEL_BIN` names the blob, and it
  defaults to `audio-tones-aaf-48k-mac`.

Set up a Zephyr workspace once with `zephyr/examples/setup.sh`. Then:

```sh
source ~/zephyrproject/.venv/bin/activate
cd ~/zephyrproject
west build -b nucleo_h753zi -d build-tones <umbrella>/zephyr/examples/apps/tones_entity \
    -- -DAPP_MODEL_BIN=<path>/my_tones_48k.bin
west flash -r openocd -d build-tones
```

- **Other checkouts:** the app finds core, avb and audio beside it in the
  umbrella. To build against other checkouts, add `-DSTATUSBAR_CORE=`,
  `-DSTATUSBAR_AVB=` and `-DSTATUSBAR_AUDIO=`.
- **Flashing:** pass `-r openocd`. The board's default runner is ST's
  programmer.
- **Size:** `west build` prints the flash and RAM used. With the default
  model it was 524,572 B of flash and 293,316 B of RAM.

Size the board build to the model:

- **`STATUSBAR_MAX_ENTITY_STREAMS`** (default 5): at least the model's
  streams in and out.
- **`APP_ENTITY_ROOM_BYTES`** (default 196,608): the RAM the entity is built
  in. A model with two AAF inputs needs 229,376. The console says how much was used at boot:
  `entity: made, <n> of <m> bytes of its room taken`. If it says
  `entity: not made`, raise it.
- **`NUCLEO_HSE_MHZ`**: leave it at 8 unless the ST-LINK's clock output has
  been set to 5 MHz. See
  [zephyr/docs/NUCLEO_H753ZI_CLOCK.md](../zephyr/docs/NUCLEO_H753ZI_CLOCK.md):
  with the wrong value the processor runs too fast.

The console is the ST-LINK's USB serial port at 115200 baud
(`/dev/ttyACM0` on Linux). Check:

```
entity state     # Ready, the grandmaster, GET_AVB_INFO
eth gptp         # asCapable, synchronized, link delay, the servo
entity streams   # each stream's counters
entity mix       # the inputs mixed into the tones
entity memory    # the entity's room and the heap
```

## 6. Check it with a controller

From any Linux machine on the same network:

```sh
statusbar-atdecc-ctl --interface=eth0 --command=list
statusbar-atdecc-monitor --interface=eth0 --enumerate --enumerate-secs=12
```

`list` should show the entity, with the numbers of talker and listener
streams the model declares. `--enumerate` walks every descriptor. Check the
`entity_model_id`, the stream formats, the clock sources and the model name.

Turn a control, then read stream counters:

```sh
statusbar-aem-control --interface=eth0 --target-entity-id=<entity ID> --descriptor-index=3            # GET
statusbar-aem-control --interface=eth0 --target-entity-id=<entity ID> --descriptor-index=3 --set=440  # SET
statusbar-aem-get-counters --interface=eth0 --target-entity-id=<entity ID> --descriptor-index=0
```

To connect a talker's stream to a listener:

```sh
statusbar-atdecc-ctl --interface=eth0 --command=connect --talker=<talker name>:0 --listener=<listener name>:0
```

`statusbar-atdecc-controller` is the same work in an interactive terminal
UI.

What to look at:

- **On a stream input's counters:** `MEDIA_LOCKED` rises once and
  `MEDIA_UNLOCKED` stays 0. `STREAM_INTERRUPTED`, `SEQ_NUM_MISMATCH` and
  `LATE_TIMESTAMP` stay at 0. `FRAMES_RX` climbs.
- **On the entity:** gPTP is synchronized, and it names the same grandmaster
  as its peers.

Common failures:

| What you see | Likely cause |
|---|---|
| `verify_models.py` says `not a Milan model` | a rule in the message: a missing CRF input, a channel list without `up_to`, a `maps` on an input port |
| the entity does not appear in `list` | no link, or the program lacks `CAP_NET_RAW` |
| a controller shows an old model | the model ID did not change; set a new `[entity] model_id` in the TOML file, or remove it so the ID is derived |
| a stream connects and no audio flows | gPTP not synchronized, a format the listener does not list, or the talker's gate waiting for a listener |
| `LATE_TIMESTAMP` climbs | the listener's presentation time has passed when the frame arrives: a loaded machine or a too-short `buffer_length` |
| the board prints `entity: not made` | `APP_ENTITY_ROOM_BYTES` or `STATUSBAR_MAX_ENTITY_STREAMS` too small for the model |
