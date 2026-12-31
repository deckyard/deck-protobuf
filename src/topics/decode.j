# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# protobuf - binary wire format to ProtoJSON. Spliced into protobuf.j via
# include.

# What one decode may use: nesting levels, and values in repeated fields and
# maps. The count in `used` is shared by every level.
def struct Budget {
    depth as int,
    elements as int,
    used as kv.Store
};

# One singular field read from the wire.
def struct Got {
    present as bool,
    isDefault as bool,
    value as json.Value
};

/**
 * Decode a binary message into its canonical ProtoJSON form.
 *
 * Keys are the JSON names; fields without presence that hold their default
 * are left out; 64-bit integers are decimal strings; enums are names (an
 * unknown number of an open enum stays a number); bytes are base64; the
 * well-known types take their special forms. Unknown fields are dropped, as
 * ProtoJSON has no place for them, and so is an unknown value of a closed
 * (proto2) enum.
 *
 * @param s {Schema} the schema
 * @param typeName {string} the message type's full name
 * @param data {bytes} the encoded message
 * @param opts? {Options} defaults written, enums as numbers, proto names as
 *   keys, a lower nesting limit, another element limit; left out, none of them
 * @return {json.Value} the message as a JSON object (or the special form of
 *   a well-known type)
 * @throws protoschema an unknown type, a field of the wrong wire type, a
 *   missing required field, a well-known type out of its range, a `maxDepth`
 *   or `maxElements` out of range
 * @throws protobuf malformed wire data or invalid UTF-8 (core `protobuf`)
 * @throws limit messages nested deeper than the limit, more values in repeated
 *   fields and maps than `maxElements`
 * @example
 *   def msg as json.Value init protobuf.decode($s, "test.v1.Point", $wire);
 *   io.printf("%s\n", json.encode($msg));   # {"x":3,"y":4}
 *   def o as protobuf.Options init protobuf.Options{emitDefaults: true};
 *   def full as json.Value init protobuf.decode($s, "test.v1.Point", $wire, $o);
 */
export func decode(s as Schema, typeName as string, data as bytes, opts? as Options) as json.Value {
    def b as Budget init Budget{
        depth: depthLimit($opts),
        elements: elementLimit($opts),
        used: kv.open()
    };
    defer kv.close($b.used);
    def md as MessageDesc init messageType($s, $typeName);
    return decodeMessage($s, $md, $data, $opts, 1, $b, $typeName);
}

/**
 * Decode a binary message straight to ProtoJSON text.
 *
 * @param s {Schema} the schema
 * @param typeName {string} the message type's full name
 * @param data {bytes} the encoded message
 * @return {string} compact JSON
 * @throws protoschema as `decode`
 * @throws protobuf malformed wire data (core `protobuf`)
 * @throws limit messages nested deeper than `MAX_DEPTH`, more values in
 *   repeated fields and maps than `MAX_ELEMENTS`
 * @example
 *   io.printf("%s\n", protobuf.toJson($s, "test.v1.Point", $wire));
 */
export func toJson(s as Schema, typeName as string, data as bytes) as string {
    return json.encode(decode($s, $typeName, $data));
}

/**
 * Refuse a message type that has a group field.
 *
 * @param md {MessageDesc} the type
 * @param path {string} where
 * @return {null} nothing
 */
func refuseGroups(md as MessageDesc, path as string) as null {
    for (def f in $md.fields) {
        if ($f.kind == "group") {
            fail("group field \"{$f.name}\" of {$md.name} is not supported", $path);
        }
    }
}

/**
 * Decode one message level and what it nests.
 *
 * @param s {Schema} the schema
 * @param md {MessageDesc} the type
 * @param data {bytes} the encoded message
 * @param o {Options} the options
 * @param depth {int} this message's nesting, 1 at the top
 * @param b {Budget} the limits of this decode
 * @param path {string} where, for errors
 * @return {json.Value} the message
 */
func decodeMessage(
    s as Schema,
    md as MessageDesc,
    data as bytes,
    o as Options,
    depth as int,
    b as Budget,
    path as string) as json.Value {
    checkDepth($depth, $b.depth, $path);
    if (isWellKnown($md.name)) {
        return decodeWellKnown($s, $md, $data, $o, $depth, $b, $path);
    }
    return decodePlain($s, $md, $data, $o, $depth, $b, $path);
}

/**
 * Decode one message level field by field, without a well-known type's
 * special form.
 *
 * @param s {Schema} the schema
 * @param md {MessageDesc} the type
 * @param data {bytes} the encoded message
 * @param o {Options} the options
 * @param depth {int} this message's nesting
 * @param b {Budget} the limits of this decode
 * @param path {string} where, for errors
 * @return {json.Value} the message as an object
 */
func decodePlain(
    s as Schema,
    md as MessageDesc,
    data as bytes,
    o as Options,
    depth as int,
    b as Budget,
    path as string) as json.Value {
    refuseGroups($md, $path);
    def seen as map of int to list of wire.Field;
    def member as map of string to int;
    for (def f in wire.decode($data)) {
        if (not maps.has($md.byNumber, $f.number)) {
            continue;
        }
        def fd as FieldDesc init $md.fields[$md.byNumber[$f.number]];
        if ($fd.oneof != "") {
            if ($fd.kind == "enum") {
                checkWire($fd, $f, false, $path + "." + $fd.name);
                if (not keeps($s, $fd, rawInts("enum", $f)[0])) {
                    continue;
                }
            }
            def previous as int init maps.get($member, $fd.oneof, $f.number);
            if ($previous != $f.number) {
                $seen = maps.delete($seen, $previous);
            }
            $member[$fd.oneof] = $f.number;
        }
        if (not maps.has($seen, $f.number)) {
            $seen[$f.number] = [];
        }
        $seen[$f.number][] = $f;
    }
    def out as json.Value init json.map();
    for (def fd in $md.fields) {
        def key as string init $fd.jsonName;
        if ($o.protoNames) {
            $key = $fd.name;
        }
        def where as string init $path + "." + $fd.name;
        def got as Got;
        if (maps.has($seen, $fd.number)) {
            $got = fieldJson($s, $fd, $seen[$fd.number], $o, $depth, $b, $where);
        } else {
            $got = fieldJson($s, $fd, [], $o, $depth, $b, $where);
        }
        if ($got.present) {
            $out = json.set($out, pointer($key), $got.value);
        }
    }
    return $out;
}

/**
 * One field of a message as ProtoJSON, and whether to write it: a field
 * without presence is left out at its default unless emitDefaults, a field
 * with presence is written whenever it is set.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param occ {list of wire.Field} its occurrences, in wire order; none when absent
 * @param o {Options} the options
 * @param depth {int} the enclosing message's nesting
 * @param b {Budget} the limits of this decode
 * @param path {string} where
 * @return {Got} the value; `present` says whether to write it
 */
func fieldJson(
    s as Schema,
    fd as FieldDesc,
    occ as list of wire.Field,
    o as Options,
    depth as int,
    b as Budget,
    path as string) as Got {
    def g as Got;
    if (len($occ) > 0) {
        if ($fd.isMap) {
            $g.value = decodeMap($s, $fd, $occ, $o, $depth, $b, $path);
            $g.present = $o.emitDefaults or json.length($g.value) > 0;
            return $g;
        }
        if ($fd.repeated) {
            $g.value = decodeRepeated($s, $fd, $occ, $o, $depth, $b, $path);
            $g.present = $o.emitDefaults or json.length($g.value) > 0;
            return $g;
        }
        $g = decodeSingular($s, $fd, $occ, $o, $depth, $b, $path);
        if ($g.present) {
            $g.present = $fd.presence or $o.emitDefaults or not $g.isDefault;
            return $g;
        }
    }
    if ($fd.required) {
        fail("required field \"{$fd.name}\" is missing", $path);
    }
    $g.present = $o.emitDefaults and not $fd.presence;
    if ($g.present) {
        $g.value = defaultJson($s, $fd, $o, $depth, $b, $path);
    }
    return $g;
}

/**
 * Check a field's wire type against its kind.
 *
 * @param fd {FieldDesc} the field
 * @param f {wire.Field} one occurrence
 * @param packedOk {bool} whether a packed occurrence is allowed here
 * @param path {string} where
 * @return {null} nothing
 */
func checkWire(fd as FieldDesc, f as wire.Field, packedOk as bool, path as string) as null {
    def want as string init wireOf($fd.kind);
    if ($f.wire == $want) {
        return;
    }
    if ($packedOk and $f.wire == "bytes" and packable($fd.kind)) {
        return;
    }
    fail("{$fd.kind} field has wire type {$f.wire}, not {$want}", $path);
}

/**
 * The raw integer values of one occurrence of a numeric or enum field: the
 * value itself, the bit pattern of a uint64 or fixed64, the bits of a float or
 * double. A packed occurrence gives several.
 *
 * @param kind {string} the field kind (not bool, string, bytes or message)
 * @param f {wire.Field} the occurrence
 * @return {list of int} the values
 */
func rawInts(kind as string, f as wire.Field) as list of int {
    match ($kind) {
        when "uint64" { return wire.asPacked("int64", $f); }
        when "fixed64", "double" { return wire.asPacked("sfixed64", $f); }
        when "float" { return wire.asPacked("fixed32", $f); }
    }
    return wire.asPacked($kind, $f);
}

/**
 * Whether an enum type has a value with this number.
 *
 * @param e {EnumDesc} the enum
 * @param n {int} the number
 * @return {bool} true if it is declared
 */
func enumHas(e as EnumDesc, n as int) as bool {
    for (def v in $e.values) {
        if ($v.number == $n) {
            return true;
        }
    }
    return false;
}

/**
 * The ProtoJSON value of an enum number.
 *
 * @param e {EnumDesc} the enum
 * @param n {int} the number
 * @param o {Options} the options
 * @return {json.Value} the name, or the number for enumsAsInts and unknown numbers
 */
func enumJson(e as EnumDesc, n as int, o as Options) as json.Value {
    if ($e.name == "google.protobuf.NullValue") {
        return jsonNull();
    }
    if (not $o.enumsAsInts) {
        for (def v in $e.values) {
            if ($v.number == $n) {
                return jsonString($v.name);
            }
        }
    }
    return jsonInt($n);
}

/**
 * The ProtoJSON value of one raw number of a field.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param n {int} the raw value from rawInts
 * @param o {Options} the options
 * @return {json.Value} the value
 */
func numberJson(s as Schema, fd as FieldDesc, n as int, o as Options) as json.Value {
    match ($fd.kind) {
        when "uint64", "fixed64" { return jsonString(unsignedText($n)); }
        when "int64", "sint64", "sfixed64" { return jsonString(convert.toString($n)); }
        when "double" { return doubleJson($n); }
        when "float" { return floatJson($n); }
        when "enum" { return enumJson($s.enums[$fd.typeName], $n, $o); }
    }
    return jsonInt($n);
}

/**
 * Count values against the element limit of the whole message, before their
 * JSON is built.
 *
 * @param b {Budget} the limits of this decode
 * @param n {int} the values about to be built
 * @param path {string} where
 * @return {null} nothing
 */
func charge(b as Budget, n as int, path as string) as null {
    if (kv.incr($b.used, "elements", $n) > $b.elements) {
        throw Error{
            kind: "limit",
            message: "protobuf: repeated fields and maps hold more than {$b.elements} values at " +
                $path
        };
    }
}

/**
 * The raw integer values of every occurrence of a repeated numeric or enum
 * field, counted against the element limit.
 *
 * @param fd {FieldDesc} the field
 * @param occ {list of wire.Field} its occurrences, in wire order
 * @param b {Budget} the limits of this decode
 * @param path {string} where
 * @return {list of int} the values
 */
func repeatedInts(
    fd as FieldDesc,
    occ as list of wire.Field,
    b as Budget,
    path as string) as list of int {
    def out as list of int;
    def single as int init 0;
    for (def f in $occ) {
        checkWire($fd, $f, true, $path);
        if ($f.wire != "bytes") {
            $single = $single + 1;
        }
    }
    charge($b, $single, $path);
    for (def f in $occ) {
        def values as list of int init rawInts($fd.kind, $f);
        if ($f.wire == "bytes") {
            charge($b, len($values), $path);
        }
        if (len($occ) == 1) {
            return $values;
        }
        for (def n in $values) {
            $out[] = $n;
        }
    }
    return $out;
}

/**
 * The values of a repeated enum field as a JSON list, without the unknown
 * numbers of a closed enum.
 *
 * @param e {EnumDesc} the enum
 * @param numbers {list of int} the raw values
 * @param o {Options} the options
 * @return {json.Value} the list
 */
func enumList(e as EnumDesc, numbers as list of int, o as Options) as json.Value {
    def names as map of int to string;
    for (def v in $e.values) {
        if (not maps.has($names, $v.number)) {
            $names[$v.number] = $v.name;
        }
    }
    def kept as list of int;
    def texts as list of string;
    for (def n in $numbers) {
        if (maps.has($names, $n)) {
            $texts[] = $names[$n];
            $kept[] = $n;
        } elseif (not $e.closed) {
            $kept[] = $n;
        }
    }
    def isNull as bool init $e.name == "google.protobuf.NullValue";
    if ($o.enumsAsInts and not $isNull) {
        return json.list($kept);
    }
    if (len($texts) == len($kept) and not $isNull) {
        return json.list($texts);
    }
    def mixed as list of json.Value;
    for (def n in $kept) {
        $mixed[] = enumJson($e, $n, $o);
    }
    return json.list($mixed);
}

/**
 * The values of a repeated `float` or `double` field as a JSON list.
 *
 * @param kind {string} `"float"` or `"double"`
 * @param numbers {list of int} the bits of each value
 * @return {json.Value} the list
 */
func floatList(kind as string, numbers as list of int) as json.Value {
    def finite as list of float;
    for (def n in $numbers) {
        if (specialFloat($kind, $n) != "") {
            break;
        }
        $finite[] = finiteFloat($kind, $n);
    }
    if (len($finite) == len($numbers)) {
        return json.list($finite);
    }
    def mixed as list of json.Value;
    for (def n in $numbers) {
        if ($kind == "float") {
            $mixed[] = floatJson($n);
        } else {
            $mixed[] = doubleJson($n);
        }
    }
    return json.list($mixed);
}

/**
 * Whether a raw value is kept: false only for an unknown number of a closed
 * enum.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param n {int} the raw value
 * @return {bool} true unless dropped
 */
func keeps(s as Schema, fd as FieldDesc, n as int) as bool {
    if ($fd.kind != "enum") {
        return true;
    }
    def e as EnumDesc init $s.enums[$fd.typeName];
    return not $e.closed or enumHas($e, $n);
}

/**
 * A repeated field as a JSON list.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param occ {list of wire.Field} its occurrences
 * @param o {Options} the options
 * @param depth {int} the enclosing message's nesting
 * @param b {Budget} the limits of this decode
 * @param path {string} where
 * @return {json.Value} the list
 */
func decodeRepeated(
    s as Schema,
    fd as FieldDesc,
    occ as list of wire.Field,
    o as Options,
    depth as int,
    b as Budget,
    path as string) as json.Value {
    if (packable($fd.kind) and $fd.kind != "bool") {
        def numbers as list of int init repeatedInts($fd, $occ, $b, $path);
        match ($fd.kind) {
            when "enum" { return enumList($s.enums[$fd.typeName], $numbers, $o); }
            when "double", "float" { return floatList($fd.kind, $numbers); }
            when "uint64", "fixed64" { return json.list(lists.map($numbers, unsignedText)); }
            when "int64", "sint64", "sfixed64" { return json.list(lists.map($numbers, intText)); }
        }
        return json.list($numbers);
    }
    if ($fd.kind == "bool") {
        def flags as list of bool;
        for (def f in $occ) {
            checkWire($fd, $f, true, $path);
            def values as list of bool init wire.asPacked("bool", $f);
            charge($b, len($values), $path);
            for (def x in $values) {
                $flags[] = $x;
            }
        }
        return json.list($flags);
    }
    charge($b, len($occ), $path);
    def texts as list of string;
    def messages as list of json.Value;
    for (def f in $occ) {
        checkWire($fd, $f, false, $path);
        match ($fd.kind) {
            when "string" { $texts[] = wire.asString($f); }
            when "bytes" { $texts[] = bytesText($f.data); }
            else {
                $messages[] = decodeMessage(
                    $s,
                    $s.messages[$fd.typeName],
                    $f.data,
                    $o,
                    $depth + 1,
                    $b,
                    $path);
            }
        }
    }
    if ($fd.kind == "message") {
        return json.list($messages);
    }
    return json.list($texts);
}

/**
 * A singular field: the last valid occurrence of a scalar, the merge of every
 * occurrence of a message.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param occ {list of wire.Field} its occurrences, at least one
 * @param o {Options} the options
 * @param depth {int} the enclosing message's nesting
 * @param b {Budget} the limits of this decode
 * @param path {string} where
 * @return {Got} the value, and whether it is present and the default
 */
func decodeSingular(
    s as Schema,
    fd as FieldDesc,
    occ as list of wire.Field,
    o as Options,
    depth as int,
    b as Budget,
    path as string) as Got {
    def g as Got;
    if ($fd.kind == "message") {
        def parts as list of bytes;
        for (def f in $occ) {
            checkWire($fd, $f, false, $path);
            $parts[] = $f.data;
        }
        $g.present = true;
        $g.value = decodeMessage(
            $s,
            $s.messages[$fd.typeName],
            binary.join($parts),
            $o,
            $depth + 1,
            $b,
            $path);
        return $g;
    }
    def f as wire.Field init $occ[len($occ) - 1];
    match ($fd.kind) {
        when "string" {
            checkWire($fd, $f, false, $path);
            def text as string init wire.asString($f);
            $g.present = true;
            $g.isDefault = $text == "";
            $g.value = jsonString($text);
            return $g;
        }
        when "bytes" {
            checkWire($fd, $f, false, $path);
            $g.present = true;
            $g.isDefault = len($f.data) == 0;
            $g.value = jsonString(bytesText($f.data));
            return $g;
        }
        when "bool" {
            checkWire($fd, $f, false, $path);
            def flag as bool init wire.asBool($f);
            $g.present = true;
            $g.isDefault = not $flag;
            $g.value = jsonBool($flag);
            return $g;
        }
    }
    def i as int init len($occ) - 1;
    while ($i >= 0) {
        checkWire($fd, $occ[$i], false, $path);
        def n as int init rawInts($fd.kind, $occ[$i])[0];
        if (not keeps($s, $fd, $n)) {
            $i = $i - 1;
            continue;
        }
        $g.present = true;
        $g.isDefault = $n == 0;
        $g.value = numberJson($s, $fd, $n, $o);
        return $g;
    }
    return $g;
}

/**
 * The ProtoJSON default of a field without presence: `0`, `"0"` for the
 * 64-bit integers, `""`, `false`, the enum value numbered 0, `[]`, `{}`; for
 * a message field, the empty message.
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the field
 * @param o {Options} the options
 * @param depth {int} the enclosing message's nesting
 * @param b {Budget} the limits of this decode
 * @param path {string} where
 * @return {json.Value} the default
 */
func defaultJson(
    s as Schema,
    fd as FieldDesc,
    o as Options,
    depth as int,
    b as Budget,
    path as string) as json.Value {
    if ($fd.isMap) {
        return json.map();
    }
    if ($fd.repeated) {
        return json.list();
    }
    match ($fd.kind) {
        when "message" {
            return decodeMessage(
                $s,
                $s.messages[$fd.typeName],
                binary.make(0),
                $o,
                $depth + 1,
                $b,
                $path);
        }
        when "string", "bytes" { return jsonString(""); }
        when "bool" { return jsonBool(false); }
        when "double", "float" { return jsonFloat(0.0); }
    }
    return numberJson($s, $fd, 0, $o);
}

/**
 * A map field as a JSON object, keys sorted (numerically for integer keys).
 *
 * @param s {Schema} the schema
 * @param fd {FieldDesc} the map field
 * @param occ {list of wire.Field} its entries, in wire order
 * @param o {Options} the options
 * @param depth {int} the enclosing message's nesting
 * @param b {Budget} the limits of this decode
 * @param path {string} where
 * @return {json.Value} the object
 */
func decodeMap(
    s as Schema,
    fd as FieldDesc,
    occ as list of wire.Field,
    o as Options,
    depth as int,
    b as Budget,
    path as string) as json.Value {
    def entry as MessageDesc init $s.messages[$fd.typeName];
    def keyFd as FieldDesc init $entry.fields[$entry.byNumber[1]];
    def valueFd as FieldDesc init $entry.fields[$entry.byNumber[2]];
    def values as map of string to json.Value;
    charge($b, len($occ), $path);
    for (def f in $occ) {
        checkWire($fd, $f, false, $path);
        def keyOcc as list of wire.Field;
        def valueOcc as list of wire.Field;
        for (def x in wire.decode($f.data)) {
            if ($x.number == 1) {
                $keyOcc[] = $x;
            } elseif ($x.number == 2) {
                $valueOcc[] = $x;
            }
        }
        def key as string init mapKeyText($s, $keyFd, $keyOcc, $o, $b, $path);
        def where as string init $path + "[\"" + $key + "\"]";
        if (len($valueOcc) == 0) {
            $values[$key] = defaultJson($s, $valueFd, $o, $depth, $b, $where);
            continue;
        }
        def got as Got init decodeSingular($s, $valueFd, $valueOcc, $o, $depth, $b, $where);
        if ($got.present) {
            $values[$key] = $got.value;
        }
    }
    def keys as list of string init maps.keys($values);
    if ($keyFd.kind == "string" or $keyFd.kind == "bool") {
        $keys = lists.sort($keys);
    } else {
        $keys = lists.sortWith($keys, compareNumbers);
    }
    def sorted as map of string to json.Value;
    for (def k in $keys) {
        $sorted[$k] = $values[$k];
    }
    return json.map($sorted);
}

/**
 * Order two decimal integer strings by value.
 *
 * @param a {string} an integer
 * @param b {string} an integer
 * @return {int} negative, zero or positive
 */
func compareNumbers(a as string, b as string) as int {
    return decimal.compare($a, $b);
}

/**
 * A map entry's key as ProtoJSON writes it: the decimal of an integer key,
 * `"true"` / `"false"`, the string itself.
 *
 * @param s {Schema} the schema
 * @param keyFd {FieldDesc} the entry's key field
 * @param occ {list of wire.Field} the key's occurrences, maybe none
 * @param o {Options} the options
 * @param b {Budget} the limits of this decode
 * @param path {string} where
 * @return {string} the key
 */
func mapKeyText(
    s as Schema,
    keyFd as FieldDesc,
    occ as list of wire.Field,
    o as Options,
    b as Budget,
    path as string) as string {
    if (len($occ) == 0) {
        match ($keyFd.kind) {
            when "string" { return ""; }
            when "bool" { return "false"; }
        }
        return "0";
    }
    def g as Got init decodeSingular($s, $keyFd, $occ, $o, 0, $b, $path);
    match (json.typeOf($g.value)) {
        when "string" { return json.asString($g.value); }
        when "bool" { if (json.asBool($g.value)) {
            return "true";
        }
        return "false"; }
    }
    return convert.toString(json.asInt($g.value));
}
