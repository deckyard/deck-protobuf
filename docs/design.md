# Design

## Scope

Protocol Buffers messages by schema: a program loads the message types of a
`FileDescriptorSet` and converts messages between the binary wire format and
canonical ProtoJSON, held as `json.Value`. The binary format itself is core
`protobuf`'s, which reads and writes fields by number and knows no schema.
This deck adds everything that needs one: names, types, enums, oneofs, maps,
packing, proto2 required fields and the well-known types. gRPC is out of
scope (it needs HTTP/2).

## Decisions

- **Schemas come from a descriptor set; a `.proto` parser is later.**
  `protoc --include_imports --descriptor_set_out` is the compiled form of a
  schema: imports resolved, names qualified, `json_name` computed, the
  proto2 / proto3 rules checked. `buf build -o` and gRPC server reflection
  give the same form. A parser that matches protoc on name resolution,
  options, defaults and validation is a project the size of this deck, and
  getting it subtly wrong would make two tools read one schema differently.
  When it comes, it produces the same `Schema`.
- **Messages are `json.Value` in ProtoJSON**, not generated structs. Jennifer
  has no code generation and no dynamic struct types, and a `json.Value` is
  the form every JSON API deck already hands around; `json.set` and the
  pointer readers edit and read it. ProtoJSON is protobuf's own JSON mapping,
  so the value is also what a REST gateway or a protoc-based tool exchanges.
- **The wire layer is core `protobuf`.** Its strictness and caps (truncation,
  overlong varints, field numbers, the field budget, UTF-8 in strings) apply
  unchanged; this deck never reads a byte itself.
- **proto2 and proto3 only; editions files are refused.** Editions resolve
  features (field presence, open or closed enums, packing, delimited message
  encoding, UTF-8 checks, JSON format) per file, message and field from
  edition defaults. Reading an editions file with proto2 or proto3 rules
  would decode some messages wrongly, so `loadDescriptorSet` refuses the set.
- **Groups load but are refused where used.** Core `protobuf` refuses the
  group wire types, so a group cannot be decoded. A set that declares one
  still loads; `decode` and `encode` refuse the message types that contain
  one. Extensions and services are skipped.
- **Unknown fields are dropped on decode**, as every ProtoJSON writer does:
  JSON has no place for them. **Unknown JSON keys are refused on encode**:
  there is no option to ignore them, as a misspelt key would otherwise
  vanish.
- **Closed (proto2) enums**: an unknown number on the wire is dropped, as
  protobuf's own parsers move it to the unknown fields, which ProtoJSON drops;
  the member of its oneof and the map entry of its key set before it stay.
  `encode` refuses it. An open (proto3) enum keeps an unknown number as a
  JSON number both ways.
- **Presence decides what is written.** A field without presence (a proto3
  scalar that is not `optional` or in a oneof, a repeated field, a map) is
  left out while it holds its default; a field with presence is written
  whenever it is set, `0` and `""` included. `Options.emitDefaults` writes the
  fields without presence too, as protoc's
  `always_print_fields_with_no_presence`; unset fields with presence stay
  out.
- **Order.** `decode` writes fields in declaration order, map keys sorted
  (numerically for integer keys, `false` before `true`), `Struct` keys sorted.
  `encode` writes fields by field number, packed as the schema says, map
  entries in the object's order with key and value always present: protoc's
  own bytes for the samples in the tests.
- **Wire semantics.** The last occurrence of a scalar wins; every occurrence
  of a singular message field is merged (their payloads concatenated and
  decoded once, which is protobuf's merge); the last member of a oneof on the
  wire wins and clears the others; packed and unpacked repeated fields mix.
- **Numbers.** 64-bit integers are decimal strings on output; a uint64 or
  fixed64 at or above 2^63 is held as its bit pattern in an `int` and written
  in decimal. Doubles and floats keep `"NaN"`, `"Infinity"` and `"-Infinity"`
  from their bits (core's readers refuse them, Jennifer has neither). A float
  is written with the fewest digits that read back as the same float32
  (`0.1`, not `0.10000000149011612`), and a value just above the largest
  float32 rounds to it, as IEEE 754 does. `-0.0` stays negative.
- **What `encode` accepts is ProtoJSON's own set of forms**, not a lenient
  mode: JSON or `.proto` field names, integers as numbers or strings
  (exponents allowed when the value is integral), floats as numbers or
  strings, base64 in either alphabet with or without padding, enum names or
  numbers, timestamps with any UTC offset. Anything outside the spec is
  refused: `"true"` for a bool, `1.5` for an integer, a timestamp with a
  lower-case `z`, a duration without its `s`.
- **The well-known types** take their ProtoJSON forms: `Timestamp` (RFC 3339,
  UTC, 0, 3, 6 or 9 fraction digits, years 1 to 9999), `Duration` (`1.5s`,
  up to +-315,576,000,000 s, seconds and nanos of one sign), `FieldMask`
  (comma-joined lowerCamelCase paths, refused when a path has no such form),
  `Struct`, `Value` (one kind must be set; NaN and the infinities are
  refused, as JSON cannot hold them), `ListValue`, `NullValue` (always
  `null`), the nine wrappers (their value) and `Any`. `Empty` is an ordinary
  message. They apply only when the set holds them, which it does when a
  schema imports them and the set was built with `--include_imports`.
- **A map entry type is checked at load**: exactly a key and a value, neither
  repeated, the key an integer, `bool` or `string`. protoc writes nothing
  else; a set that does fails in `loadDescriptorSet`, not at the first map.
- **`Any` resolves its type in the schema**: the name after the last `/` of
  the type URL must be a message type of the set. There is no resolver for
  URLs outside it. A well-known type inside is `{"@type": ..., "value": ...}`.
- **Name.** The deck and the core library are both `protobuf`. Inside the
  deck the library is `use protobuf as wire;`; a program that uses both
  renames one of them, best the library, so the deck keeps the alias its
  documentation uses.

## Errors

Data that does not fit the schema, and a schema the deck cannot use, throw
`SchemaError{kind, message, path}` with kind `"protoschema"`
(`ERROR_KIND`). `path` names where: the message type, then the field path
(`test.v1.Shape.by_id["4"].x`), or the file or type for a schema error.
Messages start `protobuf: `.

The deck does not reuse core's kind `"protobuf"`: every error of that kind is
core's `ProtobufError` struct with a byte offset, and a schema mismatch has
none. Core's `"protobuf"` (malformed wire data, invalid UTF-8, a value out of
its 32-bit range or a bool other than 0 / 1), `json`'s `"json"` (malformed
JSON text in `fromJson`) and `"limit"` pass through unchanged.

## Limits

| Limit | Default | `jennifer-tiny` | Kind |
|---|---|---|---|
| Message nesting (`Options.maxDepth`) | 100 | 24 | `"limit"` |
| Values in repeated fields and maps (`Options.maxElements`) | 1,000,000 | 1,000,000 | `"limit"` |
| Fields one message level decodes | core's field budget | core's | `"limit"` |
| JSON nodes and depth | `json`'s caps | `json`'s | `"limit"` |

Nesting counts every message level, the well-known types included (a
`Value` holding a list holding a `Value` is three). 100 is protobuf's own
default recursion limit. `jennifer-tiny` runs out of call depth at about 45
levels of a plain message, so its default leaves room for the caller's own
stack. A lower `maxDepth` is the guard for untrusted input; a higher one is
refused.

A packed value can take one wire byte and a few hundred bytes of memory, so
the values of all repeated fields and maps of a message, everything nested in
it included, count against one limit, before their JSON is built. Lists of
scalars go to `json` as one native list rather than a `json.Value` each.
`maxElements` may also be raised; core's packed-value cap and `json`'s node
cap still hold.

## Testing and validation

- The schemas and samples are in `testdata/`: a proto3 schema with every
  scalar, enums, oneofs, maps, packing, `optional` and the well-known types; a
  proto2 schema with required fields, defaults and closed enums; one with a
  group; one editions file. `tools/gen-fixtures.sh` runs protoc 37.1 over
  them and writes the descriptor sets and protoc's encoding of each
  text-format sample into `src/topics/fixtures/samples_test.j`, because the
  overlays run from a copy of `src/` alone.
- Every sample decodes to its expected ProtoJSON, and that JSON encodes to
  protoc's exact bytes (the well-known sample field by field, as `Struct`
  keys come back sorted).
- Hand-built wire data covers merging, oneof order, mixed packing, map entry
  defaults, unknown fields, unknown enum numbers, wrong wire types and the
  caps; JSON inputs cover every refusal listed above.
- The examples run on `jennifer` and `jennifer-tiny`.

## Known limitations

- No editions, extensions, groups or `.proto` parsing (above).
- A double prints with Jennifer's float form (`2.0`, `1e+21`); readers treat
  it as the same number. A JSON integer `-0` reads as `0`; `"-0"` and `-0.0`
  keep the sign.
- A NaN's payload is not kept: `"NaN"` encodes as the canonical quiet NaN.
- A `Value` holding an integer beyond 2^53 rounds it, as `number_value` is a
  double.
- `decode` builds each object one field at a time, so a message type with very
  many fields costs time quadratic in their number; repeated fields and maps
  are built in one step.

## Dependencies on the interpreter

Floor `>=0.31.0`: optional parameters and struct field defaults. No capabilities. Declares `jennifer-tiny`: the deck is pure
computation and core `protobuf` is in both binaries. No `[decks]`.
