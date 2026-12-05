<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 2.11.0

Released 2026-11-15. What the release contains, what changed in the public
APIs, how it was built and verified, and where the per-repository detail is.

2.11.0 is a small additive release over 2.10.0, the same evening. core
gains five helpers that a downstream tree built on the sockets and the
buffer builders had been carrying for itself: a way for a codec to record
its own failure in a builder chain and to see the bytes still unparsed, an
IPv4 endpoint pair for `sockaddr_in`, the `IP_MULTICAST_ALL` switch, the
`IP_PKTINFO` trio, and a durable file write. Nothing on the wire changes.
crypto, audio, avb and atdecc-control carry only the version bump.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `2.11.0`                      | `ccfe967` | `bdc8595` (2.10.0) |
| crypto           | `2.11.0`                      | `b228eb3` | `40243c9` (2.10.0) |
| audio            | `2.11.0`                      | `db8b039` | `435582c` (2.10.0) |
| avb              | `2.11.0`, `wireshark-v2.11.0` | `7575332` | `c101b6b` (2.10.0) |
| atdecc-control   | `2.11.0`                      | `6cdbc04` | `2352d58` (2.10.0) |
| umbrella         | `2.11.0`                      | `145d6b1` | `fb34f16` (2.10.0) |

The mains and the tags are on the staging remote and on all three public
mirrors (opensource, Codeberg, GitHub), verified ref-for-ref after the
push.

## What changed

### core (2.10.0 to 2.11.0, 2 commits including the version bump)

One commit, `5805827`, carries the five helpers. Each has a test.

- **A codec's own failure joins the builder chain**
  (`buffer_serializer_builder.hpp`, `buffer_deserializer_builder.hpp`).
  `fail(std::error_code)` on either builder records a failure the steps
  cannot see for themselves, a field value the codec refuses or a count
  the remaining bytes cannot hold, as the chain's error. The first error
  wins, as for every step, and an empty code records nothing. A codec no
  longer needs a sticky error of its own beside the builder's.
- **The unparsed bytes** (`BufferDeserializer::remaining()`, and
  `remaining()` / `available()` on its builder). The span from the cursor
  to the end of the buffer, for a nested parser or a length check before
  a counted field. Unaffected by the error state.
- **An IPv4 endpoint both ways** (`net_socket.hpp`).
  `ipv4_sockaddr_in(address, port)` builds the `sockaddr_in` that
  `bind()`, `connect()` and `sendto()` take, port in host order, `sin_len`
  filled where the field exists; `ipv4_endpoint(sockaddr_in)` reads the
  address and port back into an `IPv4Endpoint`. The port-less overload
  stays.
- **`IP_MULTICAST_ALL`** (`set_multicast_all(fd, on)`). Linux delivers
  every multicast group any socket on the host joined to every IPv4
  datagram socket, so a receiver joined to one AVB group also hears its
  neighbours' mDNS, SSDP and PTP groups; a receiver turns that off. Darwin
  and the BSDs filter per socket already and have no such option, so
  there `off` succeeds as the state in force and `on` fails with
  ENOPROTOOPT.
- **`IP_PKTINFO`** (`set_receive_pktinfo(fd)`, `pktinfo_of(msghdr)`,
  `destined_for(msghdr, address, interface_index)`). The socket asks for
  the control message (`IP_PKTINFO` on Linux, `IP_RECVPKTINFO` on Darwin
  and the BSDs); `pktinfo_of()` finds it in the `msghdr` that `recvmsg()`
  filled, `nullopt` when it was not asked for or the control buffer was
  too small; `destined_for()` answers whether the datagram was sent to a
  given address on a given interface, so a socket bound to a wildcard
  address can keep only the datagrams meant for its group and port.
- **A durable file write** (new `buffer/file_write.hpp`).
  `write_file_durably(dir_fd, path, bytes, mode)` and a path-only overload
  write the bytes to a temporary beside the target (`.tmp.<pid>`, opened
  for exclusive creation), sync it to the device (`fsync`, or
  `F_FULLFSYNC` on Darwin where plain `fsync` stops at the drive's cache),
  rename it over the target and sync the directory. A reader sees the old
  file or the new one, never a half-written one, and a failure at any step
  removes the temporary and leaves the target as it was. For a persisted
  entity model, a rewritten configuration, a counters file. It lives in
  `buffer` beside `FileDescriptor` because `net`, `config` and the tools
  already depend on `buffer`.

### crypto, audio, avb, atdecc-control (2.10.0 to 2.11.0, 1 commit each)

- Version bump only.

## Downstream: what a tree built on 2.10.0 must change

Nothing. No wire change, no changed signature. Added on core:
`BufferSerializerBuilder::fail()`, `BufferDeserializerBuilder::fail()`,
`remaining()` and `available()`, `BufferDeserializer::remaining()`;
`net::ipv4_sockaddr_in(address, port)`, `net::IPv4Endpoint`,
`net::ipv4_endpoint()`, `net::set_multicast_all()`,
`net::set_receive_pktinfo()`, `net::pktinfo_of()`, `net::destined_for()`;
`statusbar::write_file_durably()`. A tree carrying its own copies can drop
them.

## Build, test and verify

- The helpers landed through the CI branch flow as one core branch
  (`ci/<name>` built and tested on Linux arm64 by the cron, cherry-picked
  onto main, result tag per branch), then the five version bumps. Every
  run passed. The helpers run took two hours where a core run usually
  takes half an hour: the two builder headers and the socket header are
  included by nearly every translation unit in the umbrella, so the
  emulated arm64 container build missed its cache for all of them.
- Before push, the branch was formatted with the pinned clang-format,
  gated by the block-statement plugin, scrubbed, built and tested on macOS
  arm64 against Homebrew LLVM 23.1.5, and built and tested natively on a
  Linux arm64 node (91 of 91 in core on both).
- Suites at the tags (macOS counts): core 91, crypto 44, audio 22, avb
  176, atdecc-control 35.

## Where the detail is

- `core/docs/BUFFER_MODULE.md`: the builders' `fail()` and `remaining()`
  and `write_file_durably()` in the key types; `core/docs/NET_MODULE.md`:
  the socket helpers.
- `RELEASE_2_10_0.md`, `RELEASE_2_9_0.md`, `RELEASE_2_8_0.md`,
  `RELEASE_2_7_0.md`, `RELEASE_2_5_0.md` and `RELEASE_2_4_0.md`
  (this folder): the previous releases.
