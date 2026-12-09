<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# protobuf cheatsheet

Every export of `@deckyard/protobuf`. The guide is
[the introduction](index.md); the reasons are in [Design](design.md).

```jennifer
import "@deckyard/protobuf/" as protobuf;
```

## Schemas

| Function | Returns | Does |
|---|---|---|
| `loadDescriptorSet(set)` | `Schema` | Reads a serialized `FileDescriptorSet` (`protoc --include_imports --descriptor_set_out`); proto2 and proto3 files, editions refused |
| `messageNames(s)` | `list of string` | The message types' full names, sorted, map entry types left out |
| `enumNames(s)` | `list of string` | The enum types' full names, sorted |
| `messageType(s, name)` | `MessageDesc` | One message type by full name (`test.v1.Shape`) |
| `enumType(s, name)` | `EnumDesc` | One enum type by full name |

## Binary to ProtoJSON

| Function | Returns | Does |
|---|---|---|
| `decode(s, typeName, data)` | `json.Value` | Decodes a binary message into canonical ProtoJSON |
| `decodeWith(s, typeName, data, o)` | `json.Value` | `decode` shaped by `Options` (defaults, enum numbers, proto names, nesting) |
| `toJson(s, typeName, data)` | `string` | `decode`, as compact JSON text |

## ProtoJSON to binary

| Function | Returns | Does |
|---|---|---|
| `encode(s, typeName, v)` | `bytes` | Encodes a ProtoJSON `json.Value` into the binary wire format |
| `encodeWith(s, typeName, v, o)` | `bytes` | `encode` under `Options.maxDepth` |
| `fromJson(s, typeName, text)` | `bytes` | `encode` from JSON text |

## Constants

| Constant | Value | Meaning |
|---|---|---|
| `ERROR_KIND` | `"protoschema"` | the kind of every `SchemaError` |
| `MAX_DEPTH` | `100` | default message nesting |
| `MAX_DEPTH_TINY` | `24` | default message nesting on `jennifer-tiny` |

## Types

### `Options`

| Field | Meaning |
|---|---|
| `emitDefaults as bool` | `decodeWith` also writes fields without presence that hold their default |
| `enumsAsInts as bool` | `decodeWith` writes enum numbers instead of names |
| `protoNames as bool` | `decodeWith` keys by `.proto` field name instead of JSON name |
| `maxDepth as int` | message nesting allowed; 0 is the default, below 0 or above it refused |

### `SchemaError`

| Field | Meaning |
|---|---|
| `kind as string` | `"protoschema"` |
| `message as string` | what went wrong, starting `protobuf: ` |
| `path as string` | the type and field path (`test.v1.Shape.by_id["4"].x`), the file or type of a schema error, or `""` |

### `Schema`

| Field | Meaning |
|---|---|
| `files as list of string` | the `.proto` file names, in set order |
| `messages as map of string to MessageDesc` | message types by full name |
| `enums as map of string to EnumDesc` | enum types by full name |

### `MessageDesc`

| Field | Meaning |
|---|---|
| `name as string` | the full name |
| `syntax as string` | `"proto2"` or `"proto3"` |
| `fields as list of FieldDesc` | in declaration order |
| `oneofs as list of string` | the real oneofs' names |
| `mapEntry as bool` | the synthetic entry type of a map field |
| `byNumber as map of int to int` | field number to index in `fields` |
| `byName as map of string to int` | JSON name and `.proto` name to index in `fields` |
| `order as list of int` | indexes into `fields` by field number |

### `FieldDesc`

| Field | Meaning |
|---|---|
| `name as string` | the `.proto` name |
| `jsonName as string` | the ProtoJSON name |
| `number as int` | the field number |
| `kind as string` | the protobuf type: a scalar type, `"enum"`, `"message"` or `"group"` |
| `typeName as string` | the full name of a message or enum type, else `""` |
| `repeated as bool` | repeated (maps too) |
| `required as bool` | a proto2 `required` field |
| `packed as bool` | written packed |
| `presence as bool` | written whenever set, even at its default |
| `oneof as string` | its oneof, `""` for none |
| `isMap as bool` | a `map<K, V>` field |
| `defaultValue as string` | a proto2 `[default = ...]` as written, else `""` |

### `EnumDesc`

| Field | Meaning |
|---|---|
| `name as string` | the full name |
| `values as list of EnumValueDesc` | in declaration order |
| `closed as bool` | a proto2 enum: unknown numbers dropped on decode, refused on encode |

### `EnumValueDesc`

| Field | Meaning |
|---|---|
| `name as string` | the value's name |
| `number as int` | its number |
