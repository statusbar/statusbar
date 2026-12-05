<!-- Copyright 2026 Jeff Koftinoff <jeff.koftinoff@statusbar.com> -->
<!-- SPDX-License-Identifier: MIT -->

# statusbar 2.13.0

Released 2026-11-17. What the release contains, what changed in the public
APIs and in behaviour, how it was built and verified, and where the
per-repository detail is.

2.13.0 is a small fix release over 2.12.0, the same day, from a downstream
rebase onto 2.12.0 that put core's new net pieces in front of hardware and
build trees ours had not seen: a Wi-Fi NIC whose driver answers the ring
query with every size zero, a sysroot cross build, a Makefile generator.
Four things change, all in core's net: `ring_params()` reports a ringless
answer as no rings; `DpllClient::devices()` no longer lists a device twice
when the dump is sent again; `DpllWatch` says what it lost and leaves the
reactor after a lasting socket error; and the embedded XDP object maps a
cross build's sysroot and is rebuilt when its rule changes. Nothing on the
wire changes. crypto, audio, avb and atdecc-control carry only the version
bump.

Every tag is annotated, on the commit each repository's `main` had when
the version bump landed, pushed by name to the private origin and the
three public mirrors (opensource, codeberg, github), and verified against
all of them. At tagging time codeberg.org did not resolve from any network
we have; the codeberg mirror received its mains and tags about four hours
later, once the name was back, and the full set then verified ref-for-ref.

## The tags

| Repository       | Tag(s)                        | Commit    | Previous |
|------------------|-------------------------------|-----------|----------|
| core             | `2.13.0`                      | `4198871` | `e4878e2` (2.12.0) |
| crypto           | `2.13.0`                      | `523548a` | `d4422ac` (2.12.0) |
| audio            | `2.13.0`                      | `8f4b01d` | `42daac0` (2.12.0) |
| avb              | `2.13.0`, `wireshark-v2.13.0` | `490e162` | `129efc3` (2.12.0) |
| atdecc-control   | `2.13.0`                      | `57efcbe` | `b18a325` (2.12.0) |
| umbrella         | `2.13.0`                      | `2f9c132` | `c7c3013` (2.12.0) |

## What changed

### core (2.12.0 to 2.13.0)

- `6647f38` net: `has_rings(RingParams)` names the distinction a driver
  can blur: ETHTOOL_GRINGPARAM answered successfully with every size zero
  (some Wi-Fi drivers do this) is an interface with no rings, and
  `ring_params()` and `set_rx_ring()` now report it as
  `operation_not_supported`, the same as `lo` and the virtual devices.
  Before, the sweep test failed its rx > 0 check on such a host and the
  set test picked the interface and asked for an RX ring of zero. The
  sweep test checks `has_rings()` and that the sizes fit their maxima; the
  set test picks an interface whose RX ring is set.
- `6647f38` net: `DpllClient::devices()` collected replies into one
  vector while `netlink::Socket::request()` sends a request again after a
  reply that did not fit or a transient error, so a dump cut short listed
  its first devices twice. `dpll::DeviceDump` holds one attempt's devices:
  `restart()` in the build lambda (run once per attempt) forgets the
  attempt before, `take()` reads one reply. Test: the same reply taken,
  restarted and taken again is one device; taken twice without a restart
  is two.
- `6647f38` net, cmake: the XDP BPF object's compile maps `CMAKE_SYSROOT`
  to `/` when it is set, so a cross build's headers are named as the target
  names them and the program's identity does not move with where the
  sysroot was unpacked (`net_xdp_object_test` refuses such paths). The
  rule's own CMake file is a dependency of the object, so a generator that
  does not track command lines (Makefiles) rebuilds it when the flags
  change. Our toolchains set no sysroot and build with Ninja, so neither
  showed here; the existing object test is the check in a sysroot build.
- `1a0ce80` net: `DpllWatch` reports what it could not hand on. A new
  `dpll::Loss` (`overrun`: ENOBUFS, notifications gone while the queue was
  full; `truncated`: a datagram larger than the buffer, dropped whole;
  `failed`: a lasting socket error) reaches an optional `on_loss()`
  callback with the socket's error and the reactor time, and `losses()`
  counts them whether or not the callback is set. After `failed` the watch
  is `finished()` so the reactor drops it; `close()` clears the failure
  and `open()` starts over. EINTR is retried. Before, every recv() error
  returned silently, a truncated datagram vanished, and `finished()` was a
  constant false. Tests feed the watch through a datagram socket pair (a
  notification, an oversize datagram, a notification: two events and one
  truncation) and a descriptor that is not a socket (the reported failure
  and the finished state).

### crypto, audio, avb, atdecc-control

Version bump only.

## Downstream: what a tree built on 2.12.0 must change

Nothing in the wire formats and no changed signature. Behaviour: a NIC
whose driver answers the ring query with every size zero now reads as
`operation_not_supported` from `ring_params()` and `set_rx_ring()`, where
2.12.0 returned zeros. New on core: `net::has_rings()`,
`net::dpll::DeviceDump`, `net::dpll::Loss`, `DpllWatch::on_loss()`,
`DpllWatch::losses()`, and `DpllWatch::finished()` can now be true. A
daemon that follows a lock through `DpllWatch` should set `on_loss()` and
read the devices again on a loss, and open the watch again after `failed`.

## Build, test and verify

- Everything landed through the CI branch flow (`ci/<name>` built and
  tested on Linux arm64 by the cron, cherry-picked onto main, result tag
  per branch): two core branches, then the five version bumps. Every run
  passed first time.
- Before push, each branch was formatted with the pinned clang-format,
  gated by the block-statement plugin, scrubbed, built and tested on macOS
  arm64 against Homebrew LLVM 23.1.5, and built and tested natively on a
  Linux arm64 node (core 94 of 94 on both branches).
- Suites at the tags (macOS counts): core 94, crypto 44, audio 22, avb
  176, atdecc-control 35.

## Where the detail is

- `core/docs/NET_MODULE.md`: the interface facts and ring sizes, the dpll
  family and the watch's losses, and the XDP object's identity.
- `RELEASE_2_12_0.md`, `RELEASE_2_11_0.md` and earlier (this
  folder): the previous releases.
