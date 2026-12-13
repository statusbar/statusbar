<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 4.0.0

Released 2026-12-12. What the release contains, what changed on the wire
and in the defaults, what a tree built on 3.2.0 must change, how it was
built and verified, and where the detail is.

4.0.0 is a major release for three reasons.

1. **The umbrella's scripts moved.** Every script in the umbrella's top
   directory is in `scripts/` now, under the name it had, and nothing
   is left behind to forward to it. Every command line changes:
   `./local-build.sh` is `./scripts/local-build.sh`. The git hooks of
   every existing clone must be installed again with
   `./scripts/install-hooks.sh`. A new `scripts/dev-setup.sh`, with
   `docs/DEVELOPER_SETUP.md`, sets up a development machine and checks
   it.
2. **Every entity model ID changes** for an entity that loads a
   model. The audio-io, bridge and tone generator tools derive the ID
   from the model they load, and every shipped model changed: a
   descriptor that gives no signal source reads INVALID where the tool
   wrote ENTITY, and a configuration's descriptor_counts count only
   what the configuration owns itself. In the tone model the eight
   tone CONTROL_BLOCKs belong to the AUDIO_UNIT, and a "Host"
   CONTROL_BLOCK at the configuration holds the host's readings as two
   read-only CONTROL_ARRAY_INT16 controls in tenths. Saved state is
   kept for the model it was saved for, so a node that starts with
   another model sets the files of the old one aside.
3. **Public API changes in avb and core.** An audit of refused calls
   and of discarded `Status` results went through the MSRP and MVRP
   handlers and participants, the entity kit, the net handlers and the
   configuration parser. Some functions return nothing now, some can
   fail now, and an entity run by the shared runner needs new members.
   They are listed under Public API changes.

On top of that the release carries an entity on two AVB interfaces with
Milan redundant streams, MAAP addresses under either profile, stream
frames spread across each wake, a set of MSRP and MVRP fixes for a
network that fills a port's tables, tone generator controls grouped in
control blocks with their signal paths, read-only controls with the
host's temperature and CPU usage, array controls and units in the
aemxml tool and in `statusbar-aem-control`, a second house rule for
clang-tidy, a linuxptp variant for the gPTP profile, and many AEM
answers brought to IEEE 1722.1-2021 and Milan v1.3. crypto and audio
carry only the version bump and a reference fix.

Things that change what goes on the wire, or what a default does:

- **Entity model IDs.** With no `[entity] model_id` given, the
  audio-io, bridge and tone generator entities report an ID made from
  the model blob, the ATDECC version its descriptors are sent in and
  the profile. The same model has the same ID on every device; any
  edit of a model gives another. A `model_id` that is given stands.
  The am824-io and stereo-io tools keep the IDs they had.
- **Saved state follows the model.** The state directory has a file,
  `model`, with the entity model ID its files were saved for. A start
  under another model moves the old model's files to `model-<its ID>/`
  and takes back what this model left there. A directory written by
  3.2.0 names no model: its files are kept and the file is written.
- **Models.** A control, control block or audio cluster that names no
  signal source reads INVALID 0 (it read ENTITY 0). A configuration's
  descriptor_counts count its own controls and control blocks and
  nothing beneath another owner. A listener with a CRF input says
  MEDIA_CLOCK_SINK. The bridge and audio models have an IDENTIFY
  control.
- **The tone model**, `audio-tones-aaf.json`, new in this release. The
  eight tone CONTROL_BLOCKs belong to the AUDIO_UNIT. A "Host"
  CONTROL_BLOCK at the configuration holds the host's temperatures and
  CPU usage as two read-only CONTROL_ARRAY_INT16 controls in tenths (a
  units multiplier of 10^-1). The unknown-value flag of a reading's
  control_value_type is set at run time while the reading has an item
  that could not be read.
- **MAAP by default.** `stream.address_mode` defaults to `maap` under
  either profile, and the am824-io and stereo-io entities take their
  talker address from MAAP too; `static` keeps the fixed addresses. A
  CONNECT_TX_COMMAND that comes before the address is defended is held,
  for 1.8 s at most. A MAAP socket that will not open fails the start.
  The first ENTITY_AVAILABLE after a Link Up waits for the block, for
  5 s at most.
- **Stream frames are spread across each wake** by the entity tools
  (`stream.shaping`, `spread` by default in the tools; `none` keeps
  them back to back).
- **A gPTP lock timeout stops nothing.** An interface with no gPTP
  lock 10 s after Link Up stays advertised and waits in `Init`; it
  sent ENTITY_DEPARTING and stayed gone until its cable was pulled.
- **MSRP and MVRP:**
  - a Listener the port registered before the talker stream was handed
    to MSRP is told to the talker at the handover;
  - a declaration the participant refuses for want of a record is not
    held as made, and is tried again at each tick;
  - an entity's port keeps a Talker Advertise record for each talker
    stream of its own and a VLAN record for its own VLAN;
  - a talker whose latency grew is failed, its Talker Failed carrying
    Failure Code 7, and is advertised again with the new latency two
    LeaveAll periods after the old Advertise left; its stream output
    reports the Failure Code in GET_STREAM_INFO;
  - a listener attach the participant refuses is taken, and waits for
    room;
  - a port holds sixteen Talker Failed records by default (it held
    four);
  - a Talker Leave is told when its MSRPDU has been read, so a change
    of Talker type inside one MSRPDU tells no Leave;
  - after a Link Up the first MSRPDU declares the configured Domain,
    and the first MVRPDU the configured VLAN;
  - the wait after a Talker's withdrawal allows a JoinTime for its Lv.
- **AEM answers:**
  - SET_CONTROL holds a linear value to its control's range and step
    (BAD_ARGUMENTS), and a read-only control answers NOT_SUPPORTED;
  - a SET_STREAM_FORMAT or SET_MAX_TRANSIT_TIME of the value in force
    on a stream that runs is STREAM_IS_RUNNING;
  - ENTITY_AVAILABLE and REGISTER_UNSOLICITED_NOTIFICATION answer in
    the 2021 formats, and a TIME_LIMITED registration runs out after
    300 s;
  - LOCK_ENTITY is notified only when the lock changes hands;
  - a local identify sends IDENTIFY_NOTIFICATION, three times 150 ms
    apart;
  - under `milan13` a controller whose ADP departs stays registered
    until the controller monitor finds it gone;
  - the Milan profile makes any model a Milan device: the MVU commands
    are answered and the two Milan capability bits advertised;
  - GET_AVB_INFO reports each interface's link delay and asCapable,
    and the AVB_INTERFACE descriptor reads with its ptp4l's own data
    set;
  - a jack takes a name by SET_NAME and gives it by GET_NAME.
- **A Milan sink that leaves an IEEE 1722.1 talker** sends it one
  DISCONNECT_TX_COMMAND.
- **Stream inputs.** An AAF AVTPDU whose length is not whole sample
  frames, and an AVTPDU of another subtype on an input's stream, are
  discarded and counted UNSUPPORTED_FORMAT. A stream's AVTPDU goes to
  each input of its kind. The listener's media clock free-wheels on
  timestamps with `tu` set, and for 500 ms after.
- **The audio entity** opens the streams its model declares, and has
  no filter in its audio path: `--filter.freq_hz`, `--filter.gain_db`
  and `--filter.q` are refused by `statusbar-avb-audio-io`.
- **A `--config` file that does not load fails the parse**, as
  `--config-load` always has.
- **gPTP profile** (linuxptp4avb 0.4.9): an 802.1AS-2011 header, Pdelay
  requests that cease at the third doubled exchange and stay off five
  minutes, and no grandmaster ignored for its clock class.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `4.0.0`                       | `a172ffa` | `dfb91c1` (3.2.0) |
| crypto           | `4.0.0`                       | `a418a43` | `9bde7f6` (3.2.0) |
| audio            | `4.0.0`                       | `7177c90` | `c4620a5` (3.2.0) |
| avb              | `4.0.0`, `wireshark-v4.0.0`   | `f9dd0b2` | `55ec85f` (3.2.0) |
| atdecc-control   | `4.0.0`                       | `8e47bd3` | `5cb66f9` (3.2.0) |
| umbrella         | `4.0.0`                       | its tag   | `84a2ad3` (3.2.0) |

The umbrella's commit is the one its tag `4.0.0` names: these notes are
in it and cannot give its hash. It holds the formatter fix and the
zephyr bump listed under umbrella below. The umbrella was first tagged
4.0.0 at `fad891d`, the same day, before those and these notes, and the
tag was moved within hours. The other five tags did not move, and the
packages they build are the same.

The mains and the tags are on the staging remote and on all three public
mirrors (opensource, Codeberg, GitHub), verified ref-for-ref after the
push.

## What changed

Each item names commits on main.

### core (3.2.0 to 4.0.0, 10 commits including the version bump)

- **A second house rule, `statusbar-discarded-status`** (`7419d51`).
  The clang-tidy plugin reports a `Status` or a `StatusValue<T>` cast
  to void with no comment that says why. The audit of the SRP handlers
  found such casts on calls that could fail in ways the caller then
  got wrong. `(void)e`, `static_cast<void>(e)` and `void(e)` are all
  the cast; the check matches `std::expected` with `std::error_code`
  under any alias. The `Nodiscard` option, off by default, adds a cast
  of a call to any `[[nodiscard]]` function. `*_test.cpp` and
  `*_fuzzer.cpp` are exempt.
- **The gate runs both rules** (`d52d0fb`). `check-block-statements.sh`
  runs the block rule and the new one in one pass of clang-tidy, and
  so does the pre-commit hook. A cast fails the gate when it starts on
  a line the change touches; the casts already in the tree wait until
  somebody works on their lines. A bare
  `NOLINT(statusbar-discarded-status)` on a touched line fails.
  `STATUSBAR_DISCARDED_STATUS=0` leaves the rule out of a run. A plugin
  built before the rule existed prints `NOT CHECKED` for the casts, or
  fails under `STATUSBAR_BLOCK_STATEMENTS_STRICT=1`.
- **Config** (`8e25a7f`, `323aa5b`). A `--config=<file>` that is not
  there, or does not parse, was passed over and the tool ran on the
  settings it had. The store keeps the first such file and its error
  (`cli_config_status()`, `cli_config_refused()`), `parse_cli_args()`
  fails on it, and the example servers stop on it.
- **TCP connection pool** (`a9aaabe`). A connection whose change of
  read or write interest the multiplexer refuses is closed on the
  pool's next turn, with `on_closed()`. It waited for a wake that
  could not come. This one has no test: nothing in reach of a test
  makes the multiplexer refuse a descriptor the pool added.
- **Casts that say why** (`1042d6c`, `2891191`). Fourteen casts of a
  `Status` in net and bpf carry their reason; no behaviour changes.
- **Docs** (`9afe190`): the plugin's headers are named for the package
  that has them, `libclang-dev` on Debian and Ubuntu and
  `clang-tools-extra-devel` on Fedora.

### crypto and audio (3.2.0 to 4.0.0, 2 commits each)

The version bump, and the umbrella's container builds named where they
are now.

### avb (3.2.0 to 4.0.0, 131 commits including the version bump)

- **MAAP by default** (`2862967a`, `26c7355c`, `cf59ea28`,
  `8435b2a7`). Two entities of one kind on a network declared the same
  fixed address, and the switch refused the second reservation. The
  kit takes its addresses from MAAP under either profile, and the
  am824-io and stereo-io entities do the same through
  `HostTalkerAddresses`. `NanoAvbAcmpTalker` holds a CONNECT_TX_COMMAND
  for a stream whose address is not ready and answers it when the
  address is there, or with TALKER_DEST_MAC_FAIL after 1.8 s. A MAAP
  socket that will not open fails `start()`; it fell back to the
  static addresses with a warning. The hold on the first
  ENTITY_AVAILABLE ends by itself after 5 s.
- **Two AVB interfaces and Milan redundancy** (`976ad1c0`, `21308255`,
  `9fb433ff`, `356c3520`, `6df93953`, `b76ed683`, `33370ac2`,
  `61090ee8`, `7d0c971d`, `98deecba`, `669d45d8`, `449454a8`,
  `cbaaa7d7`, `e39a32a8`, `6d93f118`, `b994d292`, `0510c004`,
  `7ba76635`, `8f1f98cf`, `9c5b254e`, `cd2a188f`, `7dcf48bd`,
  `1adbf37c`, `3e10814b`, `5c8436e1`). An entity may run on two AVB
  networks, as Milan v1.3 Section 8 has a redundant entity do:
  `interface_1` names the network interface of AVB_INTERFACE 1, and
  `ptp.device_1` its PHC.
  - Each interface is its own gPTP end station, with its own ADP
    advertiser, MVRP, MSRP, MAAP acquirer and range file, stream port,
    link monitor and lock timeout. It adopts its own network's Domain
    and takes its grandmaster from its own ptp4l (`gptp.ptp4l_uds_1`).
  - AECP is answered out of the interface it came in on, and ACMP is
    taken and answered on the interface of its stream.
  - STREAM descriptors carry their redundant_streams list, and a model
    whose pairs are not pairs is refused.
  - Interface 1's streams carry interface 1's gPTP time; the tools
    measure the offset between the two PHCs each cycle.
  - A redundant pair of inputs renders each AVTPDU once, from whichever
    network delivers it first. A CRF input pair is one clock. A pair's
    stream format, maximum transit time and audio mappings change
    together.
  - An interface whose time offset is in doubt is kept from the
    pairs: while either clock's line is not healthy or it follows no
    grandmaster, and for 1 s after the offset's basis changes.
  - The stream tables are sized by `STATUSBAR_MAX_ENTITY_STREAMS`, 34
    by default (the data plane held 8).
  - The bridge sends each output on both interfaces of a redundant
    model, `examples/am824-aaf-bridge-redundant.json`.
  - A second interface on the first one's port, or with its MAC
    address, does not start. One interface, the default, runs as
    before.
- **Frame spreading** (`d0aa5f2b`, `549535f6`, `7b665a8b`,
  `467ce90d`). Milan v1.3 4.3.4: the frames of a wake on each
  interface leave spread evenly across it, a slot per AVTPDU the
  interface's streams owe and one spare. The waiting is a timer's
  wake: the bridge's RX timer kicks the frames that are due, and the
  tone generator runs a TX kicker timer. The bridge tool takes the
  stream RX timer's options.
- **AEM answers** (`ef8c0e6f`, `94662386`, `877efbd4`, `96322a5f`,
  `f68a7fbe`, `99f91b46`, `2b6dac97`, `fc5f77c6`, `563c2843`,
  `3d89e426`). The changes on the wire are listed at the top. Also:
  IDENTIFY_NOTIFICATION received as a command is BAD_ARGUMENTS;
  `AemCommandHandler::set_stream_running()` lets the entity say which
  streams run; `verify_models.py` holds every model to the talker and
  listener capabilities of IEEE 1722.1-2021 Tables 6-3 and 6-4.
- **IDENTIFY** (`197767ec`, `09f89b40`). `identify.led` names an LED
  of the kernel's LED class; it blinks while the IDENTIFY control is
  255. The three bridge models and the audio model have the control,
  and the packaged configurations name the Raspberry Pi 5's ACT LED.
- **A Milan profile that grants an acquisition** (`a20bd5b1`,
  `5dc6f022`). `atdecc.profile = "milan13-shared-acquire"` is the
  Milan profile with one answer changed: every ACQUIRE_ENTITY is
  SUCCESS, the acquisition keeps no controller out, and LOCK_ENTITY
  stays the one exclusive access. It is for a controller that will not
  use an entity it cannot acquire. It is named, never chosen; plain
  `milan13` answers NOT_SUPPORTED as before.
- **gPTP as the entity reports it** (`9ff543bc`, `88a54094`,
  `bab55458`, `3900b961`, `bbbccfab`). GET_AVB_INFO carries ptp4l's
  peerMeanPathDelay and asCapable for each interface, and a
  notification goes out when asCapable changes or the delay has moved
  50 ns or more. The management client reads ptp4l's DEFAULT_DATA_SET
  and the followed port's message intervals, and the AVB_INTERFACE
  descriptor reads with them. A gPTP lock timeout leaves the entity
  advertised, in `Init`.
- **The model ID and saved state** (`0e1e85c7`, `fc38a735`,
  `94b6bb29`, `3d5d0c47`, `d3c5b3fb`). The derived ID is the OUI-36
  70-B3-D5-ED-C and 28 bits of a hash of what decides the static model
  a controller reads. `AvbEntityKit::keep_control_value(symbol)` names
  a control whose value outlasts a restart: it is saved in
  `control-values`, at most once a second, and put back as a
  SET_CONTROL of it would be. A saved stream format that is the one in
  force is left alone.
- **Stream inputs** (`b8f753bd`, `ae3d669b`, `917b4d8f`, `fd7f03a3`,
  `1b91e415`, `efe64a16`, `1e40f3d7`). Every input that has a stream
  counts what none of them takes, FRAMES_RX and UNSUPPORTED_FORMAT, and
  follows the sequence for itself. An input opened from fields alone
  takes the five Milan Base channel counts. `CrfClockRecovery::hold()`
  keeps the recovered rate through uncertain timestamps.
- **AVTP tools** (`1d20d330`, `331dc785`). The AAF talker's `nsr` and
  `channels_per_frame` octets are tested as stored. The decoder says
  when a first AAF header is no whole frames, and
  `statusbar-avtp-to-wav` exits with failure; it finished with no
  audio and no reason.
- **The audio entity** (`eb9f81e5`, `d0dd45a6`, `86f1ff92`,
  `9dd87262`, `8b35f37b`, `285b0ef9`, `26b2d827`). It opens each
  stream its model declares, at the model's index. Two models beside
  `dual.json`: `audio-aaf.json`, an AAF and a CRF stream each way and
  no AM824, and `audio-tones-aaf.json`, that model with the tone
  controls. `statusbar-avb-entity` has a kind for each, `audio-aaf`
  and `audio-tones-aaf`, both Milan devices. The peak filter is gone
  from its audio path.
- **Tone generator controls** (`e1c80e95`, `cf410259`, `63c6778f`,
  `e4528c86`, `509f98a5`, `bbd91336`). `ToneBank` makes eight sine
  tones from one oscillator of two vectors of four floats: on a
  Cortex-A76 at 2.4 GHz a frame of eight channels takes 2.2 ns, and
  8.6 ns from eight scalar oscillators. In `audio-tones-aaf.json` each
  tone has a FREQUENCY control in hertz, a GAIN control in dBFS and a
  MUTE, under the symbols `tone_<n>_frequency_hz`, `tone_<n>_gain_dbfs`
  and `tone_<n>_mute`, grouped in a CONTROL_BLOCK "Tone n". A
  SET_CONTROL moves a tone while it plays. The tones start a hertz
  apart, 1000 Hz to 1007 Hz, at -20 dBFS, and what a controller sets
  is kept across a restart. The model has a second AAF input with a
  static audio map, for a controller that reads a listener's channels
  from static maps alone.
- **Signal paths and latencies** (`7d7e1d11`, `39853fab`, `156bb19d`,
  `8d284ad1`). A JSON control, control block or audio cluster names
  its signal source by symbol (`signal`), and a block its last control
  (`final_control`). The tone model says how each tone's signal runs:
  the output cluster's source is the tone's control block, the block
  ends at its mute, the mute's source is the gain, the gain's the
  frequency control, and that one, which stands for the oscillator,
  takes the audio unit's. Each of the three stages declares one sample
  at 96 kHz, 10417 ns, as its block_latency, and the cluster's
  path_latency is their sum, 31251 ns. The figures are placeholders:
  nothing was measured, and the entity delays no tone by them.
- **Read-only controls and the host's readings** (`38c8ab4e`,
  `4744edd4`, `139b11aa`, `85e40539`, `9f5fc482`, `cf21e77e`).
  - `AvbEntityKit::publish_control_value()` makes a value the entity
    measured the current value of a read-only control, and tells the
    registered controllers with an unsolicited GET_CONTROL response.
  - The kit reads the host's temperatures and CPU usage once a second
    for a model that has a control under the symbol `temperature_k` or
    `cpu_usage_percent`. A vendor control type, CPU_USAGE
    (`70-B3-D5-ED-C0-00-00-02`), is the second one's type.
  - In the tone model the two are read-only CONTROL_ARRAY_INT16
    controls in a CONTROL_BLOCK "Host" at the configuration: an item
    for each sensor and for each of four CPUs, in tenths (a units
    multiplier of 10^-1), so 3426 is 342.6 K.
  - `DescriptorStorageHandler` serves and takes an array control's
    items, reads a control value's units, and has
    `set_control_values_unknown()`: while an item of the latest
    reading could not be read, READ_DESCRIPTOR serves the control with
    the unknown-value flag of its control_value_type set. That is
    run-time state; the model's blob and the model ID are the same
    with a sensor as without.
  - The options are `sensors.hwmon`, `sensors.temperatures`,
    `sensors.cpu_times` and `sensors.period_ms`.
- **The aemxml tool** (`ee3b10b2`, `0ab7b598`, `7983359b`, `f135cba2`,
  `6c52d69b`, `1cc5c0b9`, `ffa2ca5e`, `9f083585`, `34291aca`).
  - A descriptor that gives no signal source reads INVALID.
  - A configuration counts the descriptors it owns itself. A
    controller that read a count of N as the configuration's own N
    descriptors showed a block's controls twice.
  - An audio unit and a stream port hold controls, and an audio unit
    holds control blocks: in the tone model the eight tone blocks are
    the AUDIO_UNIT's, and the configuration owns IDENTIFY and the Host
    block.
  - A control of an array value type is authored by its items
    (`array`), and a value item's unit takes its power of ten
    (`unit_multiplier`).
  - bin2json, json2xml and bin2xml keep a control block and its
    controls.
  - The committed test blobs are their models again, and a test holds
    each of the eleven to what its model compiles to.
  - `derive_aem_symbols()` scopes the controls of a configuration's
    control block under the block; the symbol generator version goes
    from 3 to 4.
- **Tools** (`a3743fb8`, `38bfe9ec`, `4dd1f6f3`).
  `statusbar-aem-control` shows and takes a value in its unit: an
  INT16 of 3426 in tenths of a kelvin reads 342.6, and `--raw` gives
  the wire numbers. It prints "not known" for a control whose
  unknown-value flag is set.
  `ControllerSimple::queued_descriptor_reads()` says how much of a
  crawl is left.
- **MSRP and MVRP** (`14593f70`, `ec2b5ae3`, `ec197d7a`, `b4545f88`,
  `574d602f`, `0d420093`, `61688db2`, `b4788ecb`, `ae85e8ac`,
  `af8bfbb8`, `2ae84b5a`, `d1ba75ed`, `b0200c9f`, `1d24a182`,
  `d9b52dfd`, `ad4c09a7`, `1189fddd`, `0b56f7a5`, `fd21c8c9`). The
  changes on the wire are listed at the top. Behind them:
  - **A listener registered before the handover is told.** MRP
    indicates a registration once. After a talker's restart with no
    Leave sent, its bridge still declares the Listener, and the port
    registers it before the entity hands its streams to MSRP. The
    stream was declared and never sent, its transmit gate shut until
    the next restart. `talker_advertise()` now reads the registration
    once for a stream the handler did not have.
  - **Refused declarations.** A participant's tables also hold what
    the port registers from the network, from link-up on. Refused, a
    talker stream read Advertising with nothing on the wire, and a
    VLAN read declared while the bridge kept the port out of it. Now
    `talker_advertise()` fails and leaves the talker table as it was;
    a stream that waits for a listener, a refused VLAN and a refused
    listener attach wait, and each `tick()` tries again. A refusal is
    logged.
  - **Records for the port's own.** The kit keeps a Talker Advertise
    record for each talker stream routed to an interface and a VLAN
    record for the VLAN of its SR class Domain
    (`keep_talker_records()`, `keep_vlan_records()`). The last Domain
    record goes to Class A.
  - **A latency that grew.** The stream reads Failed with code 7,
    `on_talker_listener` is told false, and the Advertise is declared
    again with the new latency two LeaveAll periods later. A stream
    output that declares a Talker Failed reports its Failure Code with
    MSRP_FAILURE_VALID in GET_STREAM_INFO (Milan v1.3 Table 5.9).
  - A link restart tells its hooks the time of the restart, from which
    a Milan sink starts its re-probe timer.
  - `set_mrp_timers()` of both handlers returns what the participant
    said, and the MSRP handler takes an Observer slot of its own
    whatever the configuration asks for.
- **Discarded results** (`2b2a202a`, `f8a34936`, `58ba4c88`,
  `8783848f`, `795952b9`, `f9b80291`, `b4a86443`, `618a52fe`). Each
  `Status` the entities, nanoavb and the tools cast to void was read
  to what its callee can fail on.
  - A call the stream port refuses on a real-time thread is counted
    (`PortRefusals`), and shown in each entity's final status and in
    the verbose telemetry.
  - A capture the file refuses ends the run with an error, in the
    golden capture, the retransmit tool and the MSRP test tool; a
    transmit capture's refusal is logged.
  - `start()` refuses talker specs with an index left out or given
    twice.
  - `EntityModelBuilder::status()` tells of a descriptor the model had
    no room for.
  - A net handler whose socket did not open says why
    (`open_status()`), and so do the warnings that name it.
- **Tests** (`b63eb372`): a test reads its descriptor before the blob
  is moved.
- **Docs**: the entity kit page covers saved state and the model,
  read-only controls and the host's readings, control values across a
  restart, the profile that grants an acquisition and two AVB
  interfaces; `examples/README.md` covers the host readings, the tone
  controls, controls and signal paths.

### atdecc-control (3.2.0 to 4.0.0, 10 commits including the version bump)

- **Widget bridge and its Web UI:**
  - a read-only control's new value is shown: an unsolicited
    GET_CONTROL is taken as SET_CONTROL is (`7dc19bf`);
  - a family of numbered control blocks has a section of its own,
    "Tone 1" to "Tone 8" under Tones, and a block of four controls or
    fewer is one row with the same columns in each (`0c1c0fc`);
  - an entity is shown when its whole model is read, so the controls
    of a block the configuration does not count are there
    (`95fe3b7`, `8db7457`);
  - a meter a block holds is shown with its block (`3e2375a`);
  - a control the entity does not know is shown so, a meter with no
    bars and a dash for the number, and a meter's number keeps the
    decimals of its unit's scale (`0c3791b`).
- **Proxy tools** (`db1a24a`, `fe300e0`): three casts of a `Status`
  say why the result may go.

### umbrella

- **Scripts in `scripts/`** (`2126485`, `ce80ca5`, `612cf48`). The
  eighteen scripts of the top directory moved: the builds, the package
  builds, the container builds, the image build, the formatter, the
  hooks and the machine setup. Each finds the repository root from
  where it is and runs the same from any directory. The pre-commit
  hook looks for `reformat.sh` at the root and then in `scripts/`. A
  hook installed before the move finds no formatter in the umbrella
  and lets every umbrella commit through unchecked;
  `dev-setup.sh` reports such a hook as missing.
- **`scripts/dev-setup.sh`** (`ed63b31`, `43e550a`). `--install`
  installs the distribution packages, the pinned clang-format and the
  git hooks. With no option it prints what the machine has and lacks,
  with the command that fixes each, and exits 1 while a build or a
  commit would miss something. `--packages` prints the install
  command. The package lists are in `scripts/dev-packages.sh` and go
  by the distribution in `/etc/os-release`. `docs/DEVELOPER_SETUP.md`
  goes through each step.
- **Raspberry Pi 5 image** (`2de75d0`, `2eb6d8e`, `63725d9`,
  `5990b95`). The image takes the linuxptp variant linuxptp4avb needs.
  The step that needs root is settled before anything is built, and
  on Linux it runs podman through sudo for that one step. The manifest
  names only the trees a run built packages from.
  `pi5-image/README.md` has a command line for each kind of image.
- **`scripts/reformat.sh` in a checkout without core.** The umbrella's
  `cmake/` holds links into `core/cmake`. The formatter followed them,
  so where the core submodule was not checked out the check failed and
  the pre-commit hook refused every commit. It takes only a regular
  file of `cmake/` as the umbrella's own now; core's formatter has the
  rest.
- zephyr bumped to the MAAP entity and the gPTP bench notes
  (`cbc10e3`, `3453edc`), and with these notes to the entity on
  Zephyr's gPTP, its talker and the one-hour run; linuxptp4avb to
  0.4.9 and its PHY latency note (`4db0b24`).

## Public API changes

What a tree built on 3.2.0 must change.

**Return nothing now.** Each returned a `Status` that was success on
every path. A caller that tested the result no longer compiles; one
that discarded it does.

- `MsrpParticipant::withdraw_talker()`, `withdraw_listener()` and
  `withdraw_domain()`; `MvrpParticipant::withdraw_vlan()`.
- `MsrpHandler::listener_withdraw()` and `MvrpHandler::withdraw_vlan()`.
  `MsrpHandler::talker_withdraw()` keeps its `Status`.
- `NanoAvbAdpAdvertiser::stop()`.

**Can fail now.**

- `MsrpHandler::set_mrp_timers()` and `MvrpHandler::set_mrp_timers()`
  return a `Status` (they returned nothing).
- `MsrpHandler::talker_advertise()` fails when the participant refuses
  the declaration; the call may be made again.
- `MsrpHandler::declare_domain()` returns the failure of the class
  refused and declares the other.
- `MvrpHandler::register_vlan()` fails with `VlanTableFull` when the
  participant has no record. The handler holds the VLAN and declares
  it when there is room.
- `MsrpHandler::listener_attach()` returns the state held: Waiting
  where the participant refused the declaration.
  `listener_waits_for_room()` tells that from a listener that waits
  for its talker.
- `MaapAddressAcquirer::setup()` fails with `address_not_available`
  when the socket does not open, and so does the `start()` of the kit
  and of the entities on `HostTalkerAddresses`.
- `AvbEntityKit::start()` also refuses talker specs with an index left
  out or given twice, an `interface_1` that is the first interface
  again or has its MAC address, and a model with a stream on an
  AVB_INTERFACE no network interface is configured for.
- `talker_stream_specs()` and `listener_stream_specs()` refuse a model
  whose redundant pairs are not pairs.
- `AvbEntityAudioIO::create()` fails for a model that cannot be read
  as a stream table.
- core: `parse_cli_args()` fails on a `--config` file that does not
  load.

**Needed by an entity.**

- An entity run by the shared runner provides `port_refusals()`, and
  one that uses the runner's TX kicker provides `kick_stream_tx(now)`
  and `kick_from_media_tick()`.
- The per-interface forms (`on_link_up(i, time)`,
  `on_gptp_announce(i, ...)`, `on_timeout(i, time)`, `state_string(i)`,
  `net_handlers(i)`, `set_interface_time_offset()`,
  `set_interface_usable()`) are used where an entity has them; the
  forms without an interface are interface 0's.

**Removed:** `AvbEntityAudioIO::configure_filter()`, the audio
entity's three filter configuration fields and the `--filter.*`
options of `statusbar-avb-audio-io`; the entity tools' constant entity
model IDs.

**Added:**

- srp: `MsrpParticipant::set_own_talker_advertise_records()`,
  `talker_latency_failed()` and `domain_records_free()`;
  `MvrpParticipant::set_own_vlan_records()`.
- nanoavb: `MsrpHandler::keep_talker_records()` and
  `listener_waits_for_room()`; `MvrpHandler::keep_vlan_records()`;
  `open_status()` on the MVRP, MSRP, MAAP, ATDECC and gPTP net
  handlers; `NanoAvbComponents::add_avb_interface()` with `adp(i)`,
  `mvrp(i)` and `msrp(i)`; `AemCommandHandler::set_stream_running()`,
  `set_milan_acquire()`, `controller_departed()`,
  `sending_interface()` and `notify_identification()`;
  `EntityModelBuilder::status()`; `DescriptorStorageHandler`'s
  `control_value_type()`, `current_control_values()`,
  `control_value_units()` and `set_control_values_unknown()`.
- avb_entity: `AvbEntityHost::add_avb_interface()` and the
  per-interface forms of its events and queries;
  `AvbEntityKit::keep_control_value()`, `publish_control_value()`,
  `milan_device()`, `set_interface_time_offset()` and
  `set_interface_usable()`; `TalkerStreams::set_vlan_on()`, the
  `kick_tx(now)` that is told the time and `port_refusals()`;
  `ListenerStreams::set_timestamp_hold()`;
  `StreamRxHandler::join_status()`; `StreamSpec::redundant_peer`.
- atdecc: `aem::linear_value_allowed()`, `control_value_units()` and
  `units_scale()`; `DescriptorStream`'s redundant_streams calls;
  `ControllerSimple::queued_descriptor_reads()`.
- ptpclient: `state().default_data_set` and `state().port_intervals`.
- core: `Config::cli_config_status()` and `cli_config_refused()`.
- Build options and keys: `STATUSBAR_MAX_ENTITY_STREAMS`;
  `interface_1`, `ptp.device_1`, `gptp.ptp4l_uds_1`, `stream.shaping`,
  `identify.led`, the `sensors.*` keys, and the profile
  `milan13-shared-acquire`.

**Changed:**

- `AvbEntityAudioIOConfig::stream_address_mode` left empty is `maap`
  under either profile.
- `MsrpConfig::max_talker_failed` defaults to 16, and the MSRP table
  sizes follow `STATUSBAR_MAX_ENTITY_STREAMS`.
- `AEM_SYMBOL_GENERATOR_VERSION` is 4: the symbol of a control in a
  configuration's control block changes. A stored table keeps the
  symbols it was written with.
- `AemCommandHandler::process_packet()` takes the interface a command
  came in on, 0 when left out.
- `NanoAvbNetHandlers` holds a `Status` for each handler in place of a
  bool, and a handler's `valid()` is its `open_status()` read as a
  bool.
- In the aemxml Python model classes, a control, control block or
  audio cluster built in code has INVALID as its signal source unless
  it is given one.
- The supervisor's `Timeout` leaves the state at `Init`; it went to
  `Down`.

## Not changed, and known open

- The plain `milan13` profile still answers ACQUIRE_ENTITY
  NOT_SUPPORTED.
- No credit-based shaper. The spreading is a software schedule on a
  timer's wake.
- A stream port's refusal on a real-time thread is counted and nothing
  else is done about it.
- No record is kept for a listener's side: the Talker Advertise of a
  stream an input is bound to competes with the network's streams for
  a record.
- The latencies along a tone's path are placeholders.
- No notification tells a controller that a control's unknown-value
  flag changed; it finds the flag when it reads the descriptor.
- AEMXML carries no control values; bin2json writes no selector, mixer
  or matrix; an AVB interface's controls read back as the
  configuration's.
- The casts of a `Status` already in the tree that no change has
  touched carry no reason yet.
- An interface kept from the pairs does not cover the AVTPDUs that
  arrive between a new grandmaster's first frame and the loop cycle
  that sees the change.
- PHY latency is not corrected in gPTP: `gPTP-AVB.cfg` sets neither
  ingressLatency nor egressLatency. ptp4l reads one value of each for
  a port, once, while the latency changes with the link speed.

## Packages beside the release

Not tagged 4.0.0, as they keep their own versions:

- **linuxptp4avb 0.4.9** (it was 0.4.3):
  - `gptp@.service` runs a ptp4l on each further interface, with its
    own management sockets; the package installs the template and
    never enables it.
  - The tree builds a variant of Debian's linuxptp package,
    `4.2-1+statusbar3`, which keeps the name `linuxptp` and provides
    `linuxptp-statusbar`. Its patches add two Pdelay options,
    `pdelay_multiple_resp_limit` and `pdelay_multiple_resp_tolerated`,
    both off by default, and let `clock_class_threshold` go up to 255.
    The package depends on the variant.
  - `gPTP-AVB.cfg` sets `ptp_minor_version 0`, so the header is an
    802.1AS-2011 device's; `fault_badpeernet_interval 300`;
    `allowedLostResponses 2`; `pdelay_multiple_resp_limit 3` and
    `pdelay_multiple_resp_tolerated 1`; and
    `clock_class_threshold 255`. Two gPTP ports answering on one link
    now silence the node for five minutes where it was 16 s.
  - `bench/` is a gPTP test station for the profile, on a veth pair.
  - `docs/PHY_LATENCY.md`: PHY latency is not corrected, and changes
    with link speed.
- **rtkernel**: the image build named where it is now, and nothing
  else since 3.2.0.
- **zephyr** (experimental, and outside CI; its README says what that
  means):
  - The nanoavb entity takes its talker address from MAAP (307,712 B
    of flash on a NUCLEO-H753ZI, 12 KB more).
  - It can take gPTP from Zephyr 4.5.0's own stack, as a slave, and
    then reports that stack's grandmaster, path delay and asCapable in
    ADP and GET_AVB_INFO.
  - With that it can send its AAF stream, started by hand on the
    shell: 8 channels at 96 kHz, each packet sent at the first tick of
    a 50 us timer at or after its launch time on a 125 us grid of gPTP
    time. ACMP does not start the stream and no Talker Advertise is
    declared for it.
  - `docs/TALKER_SOAK_NUCLEO_H753ZI.md` is one hour of that stream to
    a Linux peer with every frame checked: 28,827,657 sent and
    received, none dropped. The board's gPTP time wandered 0.6 ms
    either side of the grandmaster's, and the stream's timestamps
    carry that.
  - `docs/NUCLEO_H753ZI_CLOCK.md` and `docs/GPTP_PHY_LATENCY.md` are
    two notes from running Zephyr 4.5.0's gPTP sample on the board
    against a Linux peer. The board's reference clock was measured
    about 0.7 % fast. The stack corrects no PHY latency, so one metre
    of cable measured as about a microsecond; with an estimated
    correction on both ends each end measured under 35 ns, and the
    same caution holds for that estimate. `patches/zephyr-4.5.0` has
    the bench patch, which adds ingress and egress latency options to
    the STM32 Ethernet driver.

## Build, test and verify

- Every change to the packages landed through the CI branch flow. Its
  gates, in order: the commit check on every commit a branch adds; the
  native build and all tests; the house rules, both of them, on the
  lines the branch changes; the unit tests under AddressSanitizer; the
  arm64 packages.
- The MAAP, redundant stream, stream table and per-interface changes
  were mutation tested: a hundred mutants across eight commits, each
  caught. The suite passed built with 34 streams and with 8.
- The kit's functional tests ran 300 times in a loop for the kept
  control values, and 100 times for the MAAP start.
- The two-interface code is tested on tapped interfaces and on
  stand-in ptp4l sockets. The IDENTIFY LED was tested on a directory
  of plain files, not yet on an LED. The free-wheel on uncertain
  timestamps was tested on synthetic time, not yet against a
  grandmaster change on a network.
- The tagged tree was built and tested on macOS arm64 with
  `./scripts/local-build.sh`: 418 unit tests and 40 functional tests,
  all passing.
- The clang-tidy plugin was built and its tests run against LLVM 19,
  21, 22 and 23.
- `scripts/dev-setup.sh --install` and the check were run on fresh
  installs of Debian 13, Ubuntu 24.04, Ubuntu 26.04 and Fedora 44 and
  on a Fedora laptop, and the check alone on macOS with Homebrew.
- linuxptp4avb's bench runs ptp4l with the profile and software
  timestamps against a test station that loses, spoils, delays and
  doubles the Pdelay responses, or plays a grandmaster one hop away.
  With the variant and the profile all 22 verdicts pass; Debian's
  ptp4l fails the clock class 255 case. The bench proves ptp4l's logic
  and nothing about timing.
- PHY latency, on a bench: a 100BASE-TX link over one metre of cable
  measured a path delay of 967 to 988 ns, at the profile's 900 ns
  limit, and asCapable went up and down with the noise. With an
  estimated correction on both ends ptp4l measured 12 to 17 ns. The
  estimate is the whole excess split evenly between the ports. It is
  no value to configure: a correction that large leaves an unfiltered
  reading no room for its noise, and nothing ships it.
- The Zephyr nanoavb entity was built for a NUCLEO-H753ZI and for
  mps2/an385 against the tagged core and avb, by hand: no CI gate
  builds or checks the zephyr repository. In QEMU the MAAP entity
  sent four MAAP probes, the announce at 1.72 s, and its first
  ENTITY_AVAILABLE 3 ms later. On the board the talker ran for an
  hour against a Linux peer on a direct cable.

## Where the detail is

- `docs/DEVELOPER_SETUP.md`: a development machine, the hooks, what CI
  runs.
- `core/docs/BUILD_SYSTEM.md`: the house rules and the gate.
- `avb/docs/ENTITY_CONSTRUCTION_KIT.md`: saved state and the model,
  read-only controls and the host's readings, control values across a
  restart, the profiles, two AVB interfaces.
- `avb/examples/README.md`: the models, the host readings, the tone
  controls, controls, signal paths, and what the conversions leave
  out.
- `avb/docs/TOOLS.md`: the entity tools' options,
  `statusbar-aem-control` and the packaged kinds.
- `avb/docs/LINUXPTP.md`: the management client and ptp4l's own data
  set.
- `avb/docs/NANOAVB_ARCHITECTURE.md`: the supervisor and the gPTP lock
  timeout.
- `avb/docs/MILAN_ACMP.md` and `avb/docs/ACMP_STATE_MACHINES.md`: a
  Milan sink that leaves an IEEE 1722.1 talker, and the held
  CONNECT_TX_COMMAND.
- `pi5-image/README.md`: a command line for each kind of image.
- `linuxptp4avb/README.md`, `linuxptp4avb/docs/PHY_LATENCY.md` and
  `linuxptp4avb/bench/`: the profile, the variant and the bench.
- `zephyr/README.md`: what is experimental and incomplete there.
  `zephyr/docs/NUCLEO_H753ZI_CLOCK.md`,
  `zephyr/docs/GPTP_PHY_LATENCY.md` and
  `zephyr/docs/TALKER_SOAK_NUCLEO_H753ZI.md`: the board's clock, PHY
  latency, and the talker's one-hour run.
- `RELEASE_3_2_0.md` and the earlier notes (this folder): the previous
  releases.
