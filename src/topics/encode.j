# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# protobuf - ProtoJSON to the binary wire format. Spliced into protobuf.j via
# include.

# One singular scalar ready to write, and whether it holds its default.
def struct Put {
    field as wire.Field,
    isDefault as bool
};

/**
 * Encode a ProtoJSON message into the binary wire format.
 *
 * Keys may be JSON names or `.proto` names. Fields are written in field
 * number order; a field without presence that holds its default is left out,
 * repeated scalars are packed as the schema says, map entries are written in
 * the object's order. `null` stands for an absent field (except where the
 * type is `google.protobuf.Value` or `NullValue`). 64-bit integers are taken
 * as strings or numbers, floats also as `"NaN"`, `"Infinity"` and
 * `"-Infinity"`, bytes as standard or URL-safe base64, padded or not, enums
 * by name or number.
 *
 * @param s {Schema} the schema
 * @param typeName {string} the message type's full name
 * @param v {json.Value} the message in ProtoJSON form
 * @return {bytes} the encoded message
 * @throws protoschema an unknown type or field, a value of the wrong JSON
 *   type or out of its range, a field given twice, two members of one oneof,
 *   a missing required field, an unknown enum name
 * @throws limit messages nested deeper than `MAX_DEPTH`
 * @example
 *   def wire as bytes init protobuf.encode($s, "test.v1.Point", json.decode('{"x": 3, "y": 4}'));
 */
export func encode(s as Schema, typeName as string, v as json.Value) as bytes {
    return encodeWith(
        $s,
        $typeName,
        $v,
        Options{emitDefaults: false, enumsAsInts: false, protoNames: false, maxDepth: 0});
}

/**
 * `encode` under a lower nesting limit (`Options.maxDepth`; the other
 * options shape only the JSON `decodeWith` writes).
 *
 * @param s {Schema} the schema
 * @param typeName {string} the message type's full name
 * @param v {json.Value} the message in ProtoJSON form
 * @param o {Options} the options
 * @return {bytes} the encoded message
 * @throws protoschema as `encode`; a `maxDepth` out of range
 * @throws limit messages nested deeper than the limit
 * @example
 *   def o as protobuf.Options;
 *   $o.maxDepth = 8;
 *   def wire as bytes init protobuf.encodeWith($s, "test.v1.Node", $tree, $o);
 */
export func encodeWith(s as Schema, typeName as string, v as json.Value, o as Options) as bytes {
    def limit as int init depthLimit($o);
    def md as MessageDesc init messageType($s, $typeName);
    return wire.encode(encodeMessage($s, $md, $v, $o, 1, $limit, $typeName));
}

/**
 * Encode ProtoJSON text into the binary wire format.
 *
 * @param s {Schema} the schema
 * @param typeName {string} the message type's full name
 * @param text {string} the message as JSON text
 * @return {bytes} the encoded message
 * @throws json malformed JSON text, a repeated key
 * @throws protoschema as `encode`
 * @throws limit messages nested deeper than `MAX_DEPTH`
 * @example
 *   def wire as bytes init protobuf.fromJson($s, "test.v1.Point", '{"x": 3}');
 */
export func fromJson(s as Schema, typeName as string, text as string) as bytes {
    return encode($s, $typeName, json.decode($text));
}

/**
 * Encode one message level and what it nests.
 *
 * @param s {Schema} the schema
 * @param md {MessageDesc} the type
 * @param v {json.Value} the message
 * @param o {Options} the options
 * @param depth {int} its nesting, 1 at the top
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {list of wire.Field} the message's fields
 */
func encodeMessage(
    s as Schema,
    md as MessageDesc,
    v as json.Value,
    o as Options,
    depth as int,
    limit as int,
    path as string) as list of wire.Field {
    checkDepth($depth, $limit, $path);
    if (isWellKnown($md.name)) {
        return encodeWellKnown($s, $md, $v, $o, $depth, $limit, $path);
    }
    return encodePlain($s, $md, $v, $o, $depth, $limit, $path);
}

/**
 * Whether JSON null is a value for this field rather than its absence.
 *
 * @param fd {FieldDesc} the field
 * @return {bool} true for google.protobuf.Value and NullValue fields
 */
func nullIsValue(fd as FieldDesc) as bool {
    return $fd.typeName == "google.protobuf.Value" or $fd.typeName == "google.protobuf.NullValue";
}

/**
 * Encode a message object field by field.
 *
 * @param s {Schema} the schema
 * @param md {MessageDesc} the type
 * @param v {json.Value} the object
 * @param o {Options} the options
 * @param depth {int} its nesting
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {list of wire.Field} the message's fields, by field number
 */
func encodePlain(
    s as Schema,
    md as MessageDesc,
    v as json.Value,
    o as Options,
    depth as int,
    limit as int,
    path as string) as list of wire.Field {
    refuseGroups($md, $path);
    def t as string init json.typeOf($v);
    if ($t != "map") {
        fail("{$md.name} expects an object, got {$t}", $path);
    }
    def named as map of int to string;
    def given as map of int to json.Value;
    def oneofs as map of string to string;
    for (def key in json.keys($v)) {
        if (not maps.has($md.byName, $key)) {
            fail("{$md.name} has no field \"{$key}\"", $path);
        }
        def at as int init $md.byName[$key];
        def fd as FieldDesc init $md.fields[$at];
        if (maps.has($named, $at)) {
            fail("field \"{$fd.name}\" is given twice, as \"{$named[$at]}\" and \"{$key}\"", $path);
        }
        $named[$at] = $key;
        def val as json.Value init json.get($v, pointer($key));
        if (json.isNull($val) and ($fd.repeated or not nullIsValue($fd))) {
            continue;
        }
        if ($fd.oneof != "") {
            if (maps.has($oneofs, $fd.oneof)) {
                fail(
                    "oneof \"{$fd.oneof}\" has both \"{$oneofs[$fd.oneof]}\" and \"{$key}\"",
                    $path);
            }
            $oneofs[$fd.oneof] = $key;
        }
        $given[$at] = $val;
    }
    def out as list of wire.Field;
    for (def at in $md.order) {
        def fd as FieldDesc init $md.fields[$at];
        def where as string init $path + "." + $fd.name;
        if (not maps.has($given, $at)) {
            if ($fd.required) {
                fail("required field \"{$fd.name}\" is missing", $where);
            }
            continue;
        }
        def val as json.Value init $given[$at];
        if ($fd.isMap) {
            for (def f in encodeMap($s, $fd, $val, $o, $depth, $limit, $where)) {
                $out[] = $f;
            }
        } elseif ($fd.repeated) {
            for (def f in encodeRepeated($s, $fd, $val, $o, $depth, $limit, $where)) {
                $out[] = $f;
            }
        } elseif ($fd.kind == "message") {
            $out[] = wire.messageField(
                $fd.number,
                encodeMessage($s, $s.messages[$fd.typeName], $val, $o, $depth + 1, $limit, $where));
        } else {
            def p as Put init putScalar($s, $fd, $val, $where);
            if ($fd.presence or not $p.isDefault) {
                $out[] = $p.field;
            }
        }
    }
    return $out;
}

/**
 * An enum value from its name or number.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the enum field
 * @param val {json.Value} the name, number or (for NullValue) null
 * @param path {string} where
 * @return {int} the number
 */
func enumNumber(s as Schema, fd as FieldDesc, val as json.Value, path as string) as int {
    def e as EnumDesc init $s.enums[$fd.typeName];
    def t as string init json.typeOf($val);
    if ($t == "null" and $e.name == "google.protobuf.NullValue") {
        return 0;
    }
    if ($t == "string") {
        def name as string init json.asString($val);
        for (def ev in $e.values) {
            if ($ev.name == $name) {
                return $ev.number;
            }
        }
        fail("{$e.name} has no value \"{$name}\"", $path);
    }
    if ($t != "int" and $t != "float") {
        fail("{$e.name} expects a name or number, got {$t}", $path);
    }
    def n as int init jsonInteger($val, "enum", $path);
    if ($e.closed and not enumHas($e, $n)) {
        fail("{$e.name} has no value numbered {$n}", $path);
    }
    return $n;
}

/**
 * The raw value of a numeric or enum field, as rawInts reads it back.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param val {json.Value} the JSON value
 * @param path {string} where
 * @return {int} the value or bit pattern
 */
func numberRaw(s as Schema, fd as FieldDesc, val as json.Value, path as string) as int {
    match ($fd.kind) {
        when "double", "float" { return jsonFloatBits($val, $fd.kind, $path); }
        when "enum" { return enumNumber($s, $fd, $val, $path); }
    }
    return jsonInteger($val, $fd.kind, $path);
}

/**
 * The wire field of a raw numeric value.
 *
 * @param fd {FieldDesc} the field
 * @param n {int} the raw value
 * @return {wire.Field} the field
 */
func rawField(fd as FieldDesc, n as int) as wire.Field {
    match ($fd.kind) {
        when "sint32", "sint64" { return wire.sintField($fd.number, $n); }
        when "fixed32", "sfixed32", "float" { return wire.fixed32Field($fd.number, $n); }
        when "fixed64", "sfixed64", "double" { return wire.fixed64Field($fd.number, $n); }
    }
    return wire.varintField($fd.number, $n);
}

/**
 * The core packing kind that writes a field's raw values.
 *
 * @param kind {string} the field kind
 * @return {string} the kind for wire.packedField
 */
func packKind(kind as string) as string {
    match ($kind) {
        when "uint64" { return "int64"; }
        when "fixed64", "double" { return "sfixed64"; }
        when "float" { return "fixed32"; }
    }
    return $kind;
}

/**
 * A singular scalar, string or bytes value as a wire field.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param val {json.Value} the JSON value
 * @param path {string} where
 * @return {Put} the field, and whether it holds the default
 */
func putScalar(s as Schema, fd as FieldDesc, val as json.Value, path as string) as Put {
    def t as string init json.typeOf($val);
    def p as Put;
    match ($fd.kind) {
        when "bool" {
            if ($t != "bool") {
                fail("bool expects true or false, got {$t}", $path);
            }
            def b as bool init json.asBool($val);
            $p.field = wire.boolField($fd.number, $b);
            $p.isDefault = not $b;
            return $p;
        }
        when "string" {
            if ($t != "string") {
                fail("string expects a string, got {$t}", $path);
            }
            def text as string init json.asString($val);
            $p.field = wire.stringField($fd.number, $text);
            $p.isDefault = $text == "";
            return $p;
        }
        when "bytes" {
            if ($t != "string") {
                fail("bytes expects a base64 string, got {$t}", $path);
            }
            def b as bytes init textBytes(json.asString($val), $path);
            $p.field = wire.bytesField($fd.number, $b);
            $p.isDefault = len($b) == 0;
            return $p;
        }
    }
    def n as int init numberRaw($s, $fd, $val, $path);
    $p.field = rawField($fd, $n);
    $p.isDefault = $n == 0;
    return $p;
}

/**
 * A repeated field from a JSON list.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param val {json.Value} the list
 * @param o {Options} the options
 * @param depth {int} the enclosing message's nesting
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {list of wire.Field} one packed field, or one field per element
 */
func encodeRepeated(
    s as Schema,
    fd as FieldDesc,
    val as json.Value,
    o as Options,
    depth as int,
    limit as int,
    path as string) as list of wire.Field {
    def t as string init json.typeOf($val);
    if ($t != "list") {
        fail("repeated field expects a list, got {$t}", $path);
    }
    def out as list of wire.Field;
    def count as int init json.length($val);
    if ($fd.packed and $count > 0) {
        if ($fd.kind == "bool") {
            return [wire.packedField("bool", $fd.number, boolsOf($val, $path))];
        }
        if (lists.contains(
            [
                "int32",
                "uint32",
                "sint32",
                "fixed32",
                "sfixed32",
                "int64",
                "sint64",
                "sfixed64"
            ],
            $fd.kind) and allInts($val)) {
            def ints as list of int init json.asInts($val);
            for (def i in 0..$count) {
                smallInteger($ints[$i], $fd.kind, $path + "[" + convert.toString($i) + "]");
            }
            return [wire.packedField(packKind($fd.kind), $fd.number, $ints)];
        }
        def raw as list of int;
        for (def i in 0..$count) {
            $raw[] = numberRaw(
                $s,
                $fd,
                elementOf($val, $i, $path),
                $path + "[" + convert.toString($i) + "]");
        }
        return [wire.packedField(packKind($fd.kind), $fd.number, $raw)];
    }
    for (def i in 0..$count) {
        def where as string init $path + "[" + convert.toString($i) + "]";
        def x as json.Value init elementOf($val, $i, $path);
        if ($fd.kind == "message") {
            $out[] = wire.messageField(
                $fd.number,
                encodeMessage($s, $s.messages[$fd.typeName], $x, $o, $depth + 1, $limit, $where));
        } else {
            $out[] = putScalar($s, $fd, $x, $where).field;
        }
    }
    return $out;
}

/**
 * Whether every element of a JSON list is an integer within int64.
 *
 * @param val {json.Value} the list
 * @return {bool} true when json.asInts reads it
 */
func allInts(val as json.Value) as bool {
    try {
        json.asInts($val);
    } catch (e) {
        if ($e.kind != "runtime" and $e.kind != "json") {
            throw $e;
        }
        return false;
    }
    return true;
}

/**
 * A JSON list of bools.
 *
 * @param val {json.Value} the list
 * @param path {string} its place
 * @return {list of bool} the values
 */
func boolsOf(val as json.Value, path as string) as list of bool {
    def flags as list of bool;
    for (def i in 0..json.length($val)) {
        def x as json.Value init elementOf($val, $i, $path);
        def t as string init json.typeOf($x);
        if ($t != "bool") {
            fail("bool expects true or false, got {$t}", $path + "[" + convert.toString($i) + "]");
        }
        $flags[] = json.asBool($x);
    }
    return $flags;
}

/**
 * One element of a JSON list, refusing null.
 *
 * @param xs {json.Value} the list
 * @param i {int} the index
 * @param path {string} the list's place
 * @return {json.Value} the element
 */
func elementOf(xs as json.Value, i as int, path as string) as json.Value {
    def x as json.Value init json.get($xs, "/" + convert.toString($i));
    if (json.isNull($x)) {
        fail("a repeated field cannot hold null", $path + "[" + convert.toString($i) + "]");
    }
    return $x;
}

/**
 * A map field from a JSON object, one entry per key in the object's order.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the map field
 * @param val {json.Value} the object
 * @param o {Options} the options
 * @param depth {int} the enclosing message's nesting
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {list of wire.Field} the entries
 */
func encodeMap(
    s as Schema,
    fd as FieldDesc,
    val as json.Value,
    o as Options,
    depth as int,
    limit as int,
    path as string) as list of wire.Field {
    def t as string init json.typeOf($val);
    if ($t != "map") {
        fail("map field expects an object, got {$t}", $path);
    }
    def entry as MessageDesc init $s.messages[$fd.typeName];
    def keyFd as FieldDesc init $entry.fields[$entry.byNumber[1]];
    def valueFd as FieldDesc init $entry.fields[$entry.byNumber[2]];
    def out as list of wire.Field;
    for (def k in json.keys($val)) {
        def where as string init $path + "[\"" + $k + "\"]";
        def x as json.Value init json.get($val, pointer($k));
        if (json.isNull($x) and not nullIsValue($valueFd)) {
            fail("a map value cannot be null", $where);
        }
        def fields as list of wire.Field init [mapKeyField($s, $keyFd, $k, $where)];
        if ($valueFd.kind == "message") {
            $fields[] = wire.messageField(
                2,
                encodeMessage(
                    $s,
                    $s.messages[$valueFd.typeName],
                    $x,
                    $o,
                    $depth + 1,
                    $limit,
                    $where));
        } else {
            $fields[] = putScalar($s, $valueFd, $x, $where).field;
        }
        $out[] = wire.messageField($fd.number, $fields);
    }
    return $out;
}

/**
 * A map key from its JSON object key.
 *
 * @param s {Schema} the schema
 * @param keyFd {FieldDesc} the entry's key field
 * @param key {string} the object key
 * @param path {string} where
 * @return {wire.Field} the key field
 */
func mapKeyField(s as Schema, keyFd as FieldDesc, key as string, path as string) as wire.Field {
    match ($keyFd.kind) {
        when "string" { return wire.stringField(1, $key); }
        when "bool" {
            if ($key != "true" and $key != "false") {
                fail("bool map key must be \"true\" or \"false\", got \"{$key}\"", $path);
            }
            return wire.boolField(1, $key == "true");
        }
    }
    if (not isJsonNumber($key) or strings.contains($key, ".") or
        strings.contains(strings.lower($key), "e")) {
        fail("{$keyFd.kind} map key must be an integer, got \"{$key}\"", $path);
    }
    return putScalar($s, $keyFd, jsonString($key), $path).field;
}
