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

## Guides

| Page | What it covers |
|---|---|
| [Getting a schema](schema.md) | the compiled descriptor set the deck reads |
| [Reading what comes out](reading.md) | what `decode` writes for each field type and default |
| [Writing messages](writing.md) | what `encode` takes |
| [Errors](errors.md) | `SchemaError` and the error kinds |
| [Next to core `protobuf`](core.md) | using the deck beside the core library of the same name |

## Trademarks

Product and company names may be trademarks of their respective owners.
They are used only to identify the products this deck works with. This deck
is an independent project, not affiliated with, sponsored or endorsed by
Google LLC.
