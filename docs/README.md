<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar docs

The guides for each library and tool live in that submodule's own `docs/`
folder; start from its README. This folder holds what belongs to the stack as
a whole.

## Setting up a development machine

[DEVELOPER_SETUP.md](DEVELOPER_SETUP.md): what a Debian, Ubuntu, Fedora or
macOS machine needs to build the tree, run its tests and make a commit CI
will take, and the script that installs and checks it
(`scripts/dev-setup.sh`).

## Making a new AVB entity

[HOWTO_NEW_AVB_ENTITY.md](HOWTO_NEW_AVB_ENTITY.md): step by step, from a JSON
model to a compiled blob, to the program that serves it, to a running entity
on Linux, a Raspberry Pi 5 or a Zephyr board, and the controller commands that
check it.

## Raspberry Pi 5 image

[../pi5-image/README.md](../pi5-image/README.md), beside the scripts it
describes: the command line for each kind of image (tone generator, the Milan
audio entities, the bridge), the options, what a card does at first boot and
how to test and write one.

## Release notes

One file per release, for every repository at once, newest first. These are
the only copies; the submodules link here.

- [4.4.0](releases/RELEASE_4_4_0.md), 2026-12-31
- [4.3.0](releases/RELEASE_4_3_0.md), 2026-12-27
- [4.2.1](releases/RELEASE_4_2_1.md), 2026-12-20
- [4.2.0](releases/RELEASE_4_2_0.md), 2026-12-19
- [4.1.4](releases/RELEASE_4_1_4.md), 2026-12-18
- [4.1.3](releases/RELEASE_4_1_3.md), 2026-12-18
- [4.1.2](releases/RELEASE_4_1_2.md), 2026-12-18
- [4.1.1](releases/RELEASE_4_1_1.md), 2026-12-15
- [4.1.0](releases/RELEASE_4_1_0.md), 2026-12-15
- [4.0.0](releases/RELEASE_4_0_0.md), 2026-12-12
- [3.2.0](releases/RELEASE_3_2_0.md), 2026-12-05
- [3.1.0](releases/RELEASE_3_1_0.md), 2026-11-30
- [3.0.0](releases/RELEASE_3_0_0.md), 2026-11-24
- [2.15.0](releases/RELEASE_2_15_0.md), 2026-11-20
- [2.14.0](releases/RELEASE_2_14_0.md), 2026-11-19
- [2.13.0](releases/RELEASE_2_13_0.md), 2026-11-17
- [2.12.0](releases/RELEASE_2_12_0.md), 2026-11-16
- [2.11.0](releases/RELEASE_2_11_0.md), 2026-11-15
- [2.10.0](releases/RELEASE_2_10_0.md), 2026-11-15
- [2.9.0](releases/RELEASE_2_9_0.md), 2026-11-14
- [2.8.0](releases/RELEASE_2_8_0.md), 2026-11-13
- [2.7.0](releases/RELEASE_2_7_0.md), 2026-11-12
- [2.5.0](releases/RELEASE_2_5_0.md), 2026-11-10
- [2.4.0](releases/RELEASE_2_4_0.md), 2026-11-05

Releases not listed here (2.6.0, and those before 2.4.0) have no notes.

## History

Finished reports, kept for the record. They describe the code as it was.

- [REPORT_2_3_0_PI5.md](history/REPORT_2_3_0_PI5.md): the Raspberry Pi 5 rig
  and its measurements for release 2.3.0.
