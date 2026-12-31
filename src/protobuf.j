# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

/**
 * Protocol Buffers by schema: message types read from a `FileDescriptorSet`,
 * messages converted between the binary wire format and canonical ProtoJSON
 * as `json.Value`.
 *
 * The wire format itself is core `protobuf`'s; this deck adds what needs a
 * schema: field names and types, enums by name, oneofs, maps, packed
 * repeated fields, proto2 required fields and the well-known types
 * (`Timestamp`, `Duration`, the wrappers, `Struct`, `Value`, `ListValue`,
 * `FieldMask`, `Any`, `Empty`).
 *
 *   def s as protobuf.Schema init protobuf.loadDescriptorSet($set);
 *   def msg as json.Value init protobuf.decode($s, "shop.v1.Order", $wire);
 *   def back as bytes init protobuf.encode($s, "shop.v1.Order", $msg);
 *
 * A schema comes from `protoc --include_imports --descriptor_set_out=FILE`.
 * Files written with `syntax = "proto2"` or `"proto3"` are read; editions
 * files are refused. Every failure to fit data to the schema is a
 * `SchemaError` of kind `"protoschema"`; malformed wire data keeps core
 * `protobuf`'s kind `"protobuf"`, malformed JSON text `"json"`, and a reached
 * cap is `"limit"`.
 *
 * A program that also uses core `protobuf` renames one of the two, best the
 * library: `use protobuf as wire;`.
 *
 * @module protobuf
 */
use binary;
use convert;
use decimal;
use encoding;
use io;
use json;
use kv;
use lists;
use maps;
use math;
use meta;
use protobuf as wire;
use strings;

/** The error kind of every `SchemaError`. */
export def const ERROR_KIND as string init "protoschema";

/** Message nesting `decode` and `encode` follow by default. */
export def const MAX_DEPTH as int init 100;

/** The nesting default on `jennifer-tiny`, whose call depth is smaller. */
export def const MAX_DEPTH_TINY as int init 24;

/** Values `decode` reads into the repeated fields and maps of one message by default. */
export def const MAX_ELEMENTS as int init 1000000;

/**
 * Data that does not fit the schema, or a schema the deck cannot use.
 *
 * @field kind {string} always `"protoschema"`
 * @field message {string} what went wrong, starting `protobuf: `
 * @field path {string} where: the message type and the field path in it
 *   (`test.v1.Shape.tags["a"]`), or the file or type for a schema error;
 *   `""` when there is no place to name
 */
export def struct SchemaError {
    kind as string,
    message as string,
    path as string
};

/**
 * One field of a message type.
 *
 * @field name {string} the field's name in the `.proto` file
 * @field jsonName {string} its ProtoJSON name (lowerCamelCase or `json_name`)
 * @field number {int} the field number
 * @field kind {string} the protobuf type: `"double"`, `"float"`, `"int32"`,
 *   `"int64"`, `"uint32"`, `"uint64"`, `"sint32"`, `"sint64"`, `"fixed32"`,
 *   `"fixed64"`, `"sfixed32"`, `"sfixed64"`, `"bool"`, `"string"`, `"bytes"`,
 *   `"enum"`, `"message"` or `"group"`
 * @field typeName {string} the full name of the message or enum type, else `""`
 * @field repeated {bool} a repeated field (a map field too)
 * @field required {bool} a proto2 `required` field
 * @field packed {bool} written packed (proto3 default, proto2 `[packed = true]`)
 * @field presence {bool} has explicit presence: written even when it holds its
 *   default (message fields, oneof members, `optional`, every proto2 field)
 * @field oneof {string} the name of its oneof, `""` for none (a proto3
 *   `optional` field's synthetic oneof is not one)
 * @field isMap {bool} a `map<K, V>` field
 * @field defaultValue {string} a proto2 `[default = ...]`, as the descriptor
 *   writes it; `""` for none
 */
export def struct FieldDesc {
    name as string,
    jsonName as string,
    number as int,
    kind as string,
    typeName as string,
    repeated as bool,
    required as bool,
    packed as bool,
    presence as bool,
    oneof as string,
    isMap as bool,
    defaultValue as string
};

/**
 * One message type.
 *
 * @field name {string} the full name (`test.v1.Shape`)
 * @field syntax {string} `"proto2"` or `"proto3"`
 * @field fields {list of FieldDesc} in declaration order
 * @field oneofs {list of string} the names of its real oneofs
 * @field mapEntry {bool} the synthetic entry type of a map field
 * @field byNumber {map of int to int} field number -> index in `fields`
 * @field byName {map of string to int} JSON name and proto name -> index in `fields`
 * @field order {list of int} indexes into `fields` by ascending field number,
 *   the order `encode` writes them in
 */
export def struct MessageDesc {
    name as string,
    syntax as string,
    fields as list of FieldDesc,
    oneofs as list of string,
    mapEntry as bool,
    byNumber as map of int to int,
    byName as map of string to int,
    order as list of int
};

/**
 * One value of an enum type.
 *
 * @field name {string} the value's name
 * @field number {int} its number
 */
export def struct EnumValueDesc {
    name as string,
    number as int
};

/**
 * One enum type.
 *
 * @field name {string} the full name (`test.v1.Color`)
 * @field values {list of EnumValueDesc} in declaration order
 * @field closed {bool} a proto2 enum: an unknown number is dropped on decode
 *   and refused on encode; a proto3 enum keeps it as a number
 */
export def struct EnumDesc {
    name as string,
    values as list of EnumValueDesc,
    closed as bool
};

/**
 * The message and enum types of a descriptor set, by full name.
 *
 * @field files {list of string} the `.proto` file names, in set order
 * @field messages {map of string to MessageDesc} message types by full name
 * @field enums {map of string to EnumDesc} enum types by full name
 */
export def struct Schema {
    files as list of string,
    messages as map of string to MessageDesc,
    enums as map of string to EnumDesc
};

/**
 * How `decode` writes ProtoJSON, how much it reads, and how deep both
 * directions go.
 *
 * @field emitDefaults {bool} also write fields without presence that hold
 *   their default (`0`, `""`, `false`, the first enum value, `[]`, `{}`);
 *   fields with presence are written only when set, as always
 * @field enumsAsInts {bool} enum values as numbers instead of names
 * @field protoNames {bool} keys as the `.proto` field names instead of the
 *   JSON names
 * @field maxDepth {int} message nesting allowed; 0 keeps the default
 *   (`MAX_DEPTH`, `MAX_DEPTH_TINY` on `jennifer-tiny`), a negative value or
 *   one above the default is refused. Deeper data throws `"limit"`
 * @field maxElements {int} values `decode` reads into repeated fields and maps,
 *   counted over the whole message with everything nested in it; 0 keeps the
 *   default (`MAX_ELEMENTS`), a negative value is refused. More throw `"limit"`
 */
export def struct Options {
    emitDefaults as bool init false,
    enumsAsInts as bool init false,
    protoNames as bool init false,
    maxDepth as int init 0,
    maxElements as int init 0
};

include "topics/scalars.j";
include "topics/schema.j";
include "topics/wellknown.j";
include "topics/decode.j";
include "topics/encode.j";
