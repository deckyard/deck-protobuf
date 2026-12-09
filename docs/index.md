<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# @deckyard/protobuf

Protocol Buffers messages by schema. The deck reads the message types of a
`FileDescriptorSet` and converts messages between the binary wire format and
canonical ProtoJSON, held as a `json.Value`: field names instead of numbers,
enums by name, 64-bit integers as strings, timestamps as RFC 3339. Core
`protobuf` does the wire format by field number; this deck adds the schema.

## A first message

```jennifer
use fs;
use io;
use json;

import "@deckyard/protobuf/" as protobuf;

def s as protobuf.Schema init protobuf.loadDescriptorSet(fs.readBytes("shop.pb"));

def wire as bytes init protobuf.fromJson($s, "shop.v1.Order", '{"id": "o-17", "total": "1999"}');
def order as json.Value init protobuf.decode($s, "shop.v1.Order", $wire);
io.printf("%s\n", json.asString($order, "/id"));
```

`decode` returns a `json.Value`: read it with the `json` pointer readers,
change it with `json.set`, and hand it back to `encode`. `toJson` and
`fromJson` do the same with JSON text.

## Getting a schema

The deck reads the compiled form of `.proto` files, a serialized
`FileDescriptorSet` (of the `google.protobuf` package):

```sh
protoc --include_imports --descriptor_set_out=shop.pb -I proto shop/v1/order.proto
buf build -o shop.pb      # the same, with buf
```

`--include_imports` puts the imported files into the set too; without it
a field that names an imported type (a `Timestamp`, a message of another
file) makes `loadDescriptorSet` throw. A gRPC server with reflection
hands out the same descriptors.

Files with `syntax = "proto2"` and `"proto3"` are read. An editions file
(`edition = "2023"`) is refused, as are message types with a proto2 `group`
when they are decoded or encoded. Extensions are skipped.

`messageNames`, `messageType`, `enumNames` and `enumType` show what a set
holds; `examples/describe.j` prints it.

## Reading what comes out

| Protobuf | ProtoJSON |
|---|---|
| `int32`, `uint32`, `sint32`, `fixed32`, `sfixed32` | number |
| `int64`, `uint64`, `sint64`, `fixed64`, `sfixed64` | string of digits (`"-5"`, `"18446744073709551615"`) |
| `double`, `float` | number, or `"NaN"`, `"Infinity"`, `"-Infinity"` |
| `bool` | `true` / `false` |
| `string` | string |
| `bytes` | standard base64 with padding |
| enum | the value's name; an unknown number of a proto3 enum stays a number |
| message | object, keys in lowerCamelCase (the `json_name`) |
| `repeated` | list |
| `map<K, V>` | object; keys as strings, sorted |
| `Timestamp` | `"2026-12-09T06:30:00Z"`, UTC, 0, 3, 6 or 9 fraction digits |
| `Duration` | `"1.5s"`, `"-0.000000001s"` |
| `FieldMask` | `"name,origin.caption"` |
| `Struct`, `Value`, `ListValue` | any JSON |
| `NullValue` | `null` |
| the wrappers (`Int32Value`, `StringValue`, ...) | their value, or absent |
| `Any` | `{"@type": url, ...fields}`, or `{"@type": url, "value": ...}` around a well-known type |

A field is left out while it holds its default (`0`, `""`, `false`, the
first enum value, `[]`, `{}`), unless it has presence: a message field, a
oneof member, a proto3 `optional` field or any proto2 field is written
whenever it is set. Unknown fields on the wire are dropped, and so is an
unknown number of a proto2 enum.

`decodeWith` and an `Options` change that:

```jennifer
def o as protobuf.Options;
$o.emitDefaults = true;    # also the fields without presence that hold their default
$o.enumsAsInts = true;     # enum numbers instead of names
$o.protoNames = true;      # the .proto field names (taken_at) instead of takenAt
def full as json.Value init protobuf.decodeWith($s, "shop.v1.Order", $wire, $o);
```

## Writing messages

`encode` takes what `decode` writes and the other forms ProtoJSON allows:
`.proto` field names as well as JSON names, integers as numbers or strings,
floats as strings, URL-safe or unpadded base64, enum numbers, timestamps with
an offset (`"2026-12-09T07:30:00+01:00"`). `null` means the field is absent
(for a `Value` field it is JSON null). Fields go out by field number,
repeated scalars packed as the schema says.

It refuses a key the type does not have, a field given under both of its
names, two members of one oneof, a value of the wrong JSON type or out of
range, an unknown enum name, and a missing proto2 `required` field.

## Errors

| Kind | Thrown for |
|---|---|
| `"protoschema"` | data that does not fit the schema, or a schema the deck cannot use: a `SchemaError` |
| `"protobuf"` | malformed wire data, invalid UTF-8 in a string, a 32-bit value out of range (core `protobuf`'s `ProtobufError`) |
| `"json"` | malformed JSON text given to `fromJson` |
| `"limit"` | messages nested deeper than `Options.maxDepth`; core's field budget; `json`'s node caps |

`SchemaError{kind, message, path}` names the place in `path`: the type, then
the field path (`shop.v1.Order.items[2].sku`).

```jennifer
try {
    def wire as bytes init protobuf.fromJson($s, "shop.v1.Order", $text);
} catch (e) {
    if ($e.kind == protobuf.ERROR_KIND) {
        def se as protobuf.SchemaError init $e;
        io.printf("%s at %s\n", $se.message, $se.path);
    } else {
        throw $e;
    }
}
```

Messages nest at most 100 levels by default (24 on `jennifer-tiny`); set
`Options.maxDepth` lower for untrusted input.

## Next to core `protobuf`

The deck's alias, `protobuf`, is also the name of the core library. A program
that uses both renames one of them, the core library most simply:

```jennifer
use protobuf as wire;
import "@deckyard/protobuf/" as protobuf;

def frame as wire.DelimitedRead init wire.readDelimited($stream, 0);
def msg as json.Value init protobuf.decode($s, "demo.v1.Reading", $frame.data);
```

The table rows above name the well-known types without their package,
`google.protobuf`.

## Trademarks

Product and company names may be trademarks of their respective owners.
They are used only to identify the products this deck works with. This deck
is an independent project, not affiliated with, sponsored or endorsed by
Google LLC.
