# @deckyard/protobuf

[![test](https://github.com/deckyard/deck-protobuf/actions/workflows/test.yml/badge.svg)](https://github.com/deckyard/deck-protobuf/actions/workflows/test.yml)
[![Documentation](https://img.shields.io/badge/docs-github%20pages-blue)](https://deckyard.github.io/deck-protobuf/)
[![release](https://img.shields.io/github/v/release/deckyard/deck-protobuf)](https://github.com/deckyard/deck-protobuf/releases/latest)

Protocol Buffers by schema for [Jennifer](https://jennifer-lang.dev/)
programs: message types from a `FileDescriptorSet`, messages converted
between the binary wire format and canonical ProtoJSON as `json.Value`,
including the well-known types. Built on core `protobuf`, which handles the
wire format by field number. No gRPC.

**[Documentation](https://deckyard.github.io/deck-protobuf/)**

## Install

```sh
jvc add @deckyard/protobuf
```

This vendors the deck to `vendor/deckyard/protobuf/`. Without `jvc`, unpack the
`src/` subtree of a release archive (`deckyard-protobuf-<version>.tar.gz`) there.

## Usage

```sh
protoc --include_imports --descriptor_set_out=shop.pb shop/v1/order.proto
```

```jennifer
use fs;
use io;
use json;

import "@deckyard/protobuf/" as protobuf;

def s as protobuf.Schema init protobuf.loadDescriptorSet(fs.readBytes("shop.pb"));
def order as json.Value init protobuf.decode($s, "shop.v1.Order", fs.readBytes("order.bin"));
io.printf("%s\n", json.encodePretty($order));

def wire as bytes init protobuf.encode($s, "shop.v1.Order", json.set($order, "/note", "gift"));
```

## Requirements

Jennifer 0.29.0 or newer (core `protobuf`). Pure computation: no network,
no binaries, no capabilities. Runs on `jennifer-tiny`. Schemas are compiled
with protoc or buf beforehand; proto2 and proto3 files are read, editions
files are not yet.

## Development

```sh
tools/check-all.sh                   # the full gate, as CI runs it
jennifer test src/protobuf_test.j    # the test overlay
tools/gen-fixtures.sh                # regenerate the protoc fixtures from testdata/
tools/check-docs.sh                  # docs against the code
tools/pack.sh dist                   # build the release archive
```

## Licence

LGPL-3.0-only, see [LICENSE](LICENSE). Copyright (C) 2026 mplx &lt;mplx@jennifer-lang.dev&gt;.

`tools/check-headers.sh` checks every source file's SPDX header against
`deck.toml`.

## Trademarks

Product and company names may be trademarks of their respective owners.
They are used only to identify the products this deck works with. This deck
is an independent project, not affiliated with, sponsored or endorsed by
Google LLC.
