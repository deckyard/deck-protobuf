# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# protobuf - reading a FileDescriptorSet into a Schema, and looking types up
# in it. Spliced into protobuf.j via include.

# A field as the descriptor states it, before its type name is resolved.
def struct RawField {
    desc as FieldDesc,
    label as int,
    typeNumber as int,
    oneofIndex as int,
    proto3Optional as bool,
    packedSet as bool,
    packedValue as bool
};

# A message as the descriptor states it.
def struct RawMessage {
    name as string,
    syntax as string,
    file as string,
    fields as list of RawField,
    oneofs as list of string,
    mapEntry as bool
};

# What the files of a set declare, gathered before resolution.
def struct Gathered {
    files as list of string,
    messages as list of RawMessage,
    enums as map of string to EnumDesc
};

/**
 * Read a schema from a serialized `google.protobuf.FileDescriptorSet`, as
 * `protoc --include_imports --descriptor_set_out=FILE` writes it. Every type a
 * field names must be in the set, so build it with `--include_imports`.
 *
 * Files with `syntax = "proto2"` or `"proto3"` are read; an editions file is
 * refused. Extensions and services are skipped. A group field is kept in the
 * schema as kind `"group"`; `decode` and `encode` refuse the message types
 * that contain one.
 *
 * @param set {bytes} the descriptor set
 * @return {Schema} the message and enum types by full name
 * @throws protoschema an editions file, a type name that names nothing in the
 *   set, a type defined twice, a map entry type without a key and a value or
 *   with a key type no map can have, a descriptor field of the wrong wire type
 * @throws protobuf malformed wire data (core `protobuf`)
 * @example
 *   def s as protobuf.Schema init protobuf.loadDescriptorSet(fs.readBytes("shop.pb"));
 */
export func loadDescriptorSet(set as bytes) as Schema {
    def g as Gathered;
    for (def f in wire.decode($set)) {
        if ($f.number == 1) {
            $g = gatherFile($g, descBytes($f, "FileDescriptorSet.file", ""));
        }
    }
    return resolve($g);
}

/**
 * The full names of the schema's message types, sorted.
 *
 * @param s {Schema} the schema
 * @return {list of string} the names, map entry types left out
 */
export func messageNames(s as Schema) as list of string {
    def out as list of string;
    for (def name in $s.messages) {
        if (not $s.messages[$name].mapEntry) {
            $out[] = $name;
        }
    }
    return lists.sort($out);
}

/**
 * The full names of the schema's enum types, sorted.
 *
 * @param s {Schema} the schema
 * @return {list of string} the names
 */
export func enumNames(s as Schema) as list of string {
    return lists.sort(maps.keys($s.enums));
}

/**
 * A message type by full name.
 *
 * @param s {Schema} the schema
 * @param name {string} the full name, without a leading dot (`test.v1.Shape`)
 * @return {MessageDesc} the type
 * @throws protoschema no such message type
 */
export func messageType(s as Schema, name as string) as MessageDesc {
    if (not maps.has($s.messages, $name)) {
        fail("no message type \"{$name}\" in the schema", $name);
    }
    return $s.messages[$name];
}

/**
 * An enum type by full name.
 *
 * @param s {Schema} the schema
 * @param name {string} the full name, without a leading dot
 * @return {EnumDesc} the type
 * @throws protoschema no such enum type
 */
export func enumType(s as Schema, name as string) as EnumDesc {
    if (not maps.has($s.enums, $name)) {
        fail("no enum type \"{$name}\" in the schema", $name);
    }
    return $s.enums[$name];
}

/**
 * A descriptor field holding bytes.
 *
 * @param f {wire.Field} the field
 * @param what {string} the descriptor field, for errors
 * @param path {string} where, for errors
 * @return {bytes} the payload
 */
func descBytes(f as wire.Field, what as string, path as string) as bytes {
    if ($f.wire != "bytes") {
        fail("malformed descriptor: {$what} is {$f.wire}, not bytes", $path);
    }
    return $f.data;
}

/**
 * A descriptor field holding a string.
 *
 * @param f {wire.Field} the field
 * @param what {string} the descriptor field, for errors
 * @param path {string} where, for errors
 * @return {string} the text
 */
func descString(f as wire.Field, what as string, path as string) as string {
    descBytes($f, $what, $path);
    return wire.asString($f);
}

/**
 * A descriptor field holding a varint.
 *
 * @param f {wire.Field} the field
 * @param what {string} the descriptor field, for errors
 * @param path {string} where, for errors
 * @return {int} the value
 */
func descInt(f as wire.Field, what as string, path as string) as int {
    if ($f.wire != "varint") {
        fail("malformed descriptor: {$what} is {$f.wire}, not varint", $path);
    }
    return $f.value;
}

/**
 * A name inside a scope.
 *
 * @param scope {string} the package or enclosing type, "" for none
 * @param name {string} the simple name
 * @return {string} the full name
 */
func qualify(scope as string, name as string) as string {
    if ($scope == "") {
        return $name;
    }
    return $scope + "." + $name;
}

/**
 * Gather one FileDescriptorProto.
 *
 * @param g {Gathered} what earlier files declared
 * @param data {bytes} the FileDescriptorProto
 * @return {Gathered} with this file's types added
 */
func gatherFile(g as Gathered, data as bytes) as Gathered {
    def fields as list of wire.Field init wire.decode($data);
    def file as string;
    def pkg as string;
    def syntax as string init "proto2";
    for (def f in $fields) {
        match ($f.number) {
            when 1 { $file = descString($f, "FileDescriptorProto.name", ""); }
            when 2 { $pkg = descString($f, "FileDescriptorProto.package", $file); }
            when 12 { $syntax = descString($f, "FileDescriptorProto.syntax", $file); }
            when 14 { $syntax = "editions"; }
        }
    }
    if ($syntax == "") {
        $syntax = "proto2";
    }
    if ($syntax == "editions") {
        fail("{$file} uses editions; only proto2 and proto3 files are supported", $file);
    }
    if ($syntax != "proto2" and $syntax != "proto3") {
        fail("{$file} has unknown syntax \"{$syntax}\"", $file);
    }
    $g.files[] = $file;
    for (def f in $fields) {
        match ($f.number) {
            when 4 {
                $g = gatherMessage(
                    $g,
                    descBytes($f, "FileDescriptorProto.message_type", $file),
                    $pkg,
                    $syntax,
                    $file);
            }
            when 5 {
                def e as EnumDesc init readEnum(
                    descBytes($f, "FileDescriptorProto.enum_type", $file),
                    $pkg,
                    $syntax == "proto2",
                    $file);
                $g = addEnum($g, $e, $file);
            }
        }
    }
    return $g;
}

/**
 * Add an enum type, refusing a second definition of its name.
 *
 * @param g {Gathered} the types so far
 * @param e {EnumDesc} the enum
 * @param file {string} its file, for errors
 * @return {Gathered} with the enum added
 */
func addEnum(g as Gathered, e as EnumDesc, file as string) as Gathered {
    if (maps.has($g.enums, $e.name)) {
        fail("type \"{$e.name}\" is defined twice", $file);
    }
    $g.enums[$e.name] = $e;
    return $g;
}

/**
 * Gather one DescriptorProto and the types nested in it.
 *
 * @param g {Gathered} the types so far
 * @param data {bytes} the DescriptorProto
 * @param scope {string} the enclosing package or type
 * @param syntax {string} the file's syntax
 * @param file {string} the file, for errors
 * @return {Gathered} with this message and its nested types added
 */
func gatherMessage(
    g as Gathered,
    data as bytes,
    scope as string,
    syntax as string,
    file as string) as Gathered {
    def fields as list of wire.Field init wire.decode($data);
    def m as RawMessage;
    $m.syntax = $syntax;
    $m.file = $file;
    for (def f in $fields) {
        if ($f.number == 1) {
            $m.name = qualify($scope, descString($f, "DescriptorProto.name", $file));
        }
    }
    for (def f in $fields) {
        match ($f.number) {
            when 2 {
                $m.fields[] = readField(descBytes($f, "DescriptorProto.field", $m.name), $m.name);
            }
            when 3 {
                $g = gatherMessage(
                    $g,
                    descBytes($f, "DescriptorProto.nested_type", $m.name),
                    $m.name,
                    $syntax,
                    $file);
            }
            when 4 {
                def e as EnumDesc init readEnum(
                    descBytes($f, "DescriptorProto.enum_type", $m.name),
                    $m.name,
                    $syntax == "proto2",
                    $file);
                $g = addEnum($g, $e, $file);
            }
            when 7 {
                def entry as int init optionInt(
                    descBytes($f, "DescriptorProto.options", $m.name),
                    7,
                    "MessageOptions.map_entry",
                    $m.name);
                $m.mapEntry = $entry > 0;
            }
            when 8 {
                $m.oneofs[] = nameOf(
                    descBytes($f, "DescriptorProto.oneof_decl", $m.name),
                    "OneofDescriptorProto.name",
                    $m.name);
            }
        }
    }
    $g.messages[] = $m;
    return $g;
}

/**
 * Read one FieldDescriptorProto.
 *
 * @param data {bytes} the FieldDescriptorProto
 * @param owner {string} the message's full name, for errors
 * @return {RawField} the field, its type name not yet resolved
 */
func readField(data as bytes, owner as string) as RawField {
    def r as RawField;
    $r.oneofIndex = -1;
    for (def f in wire.decode($data)) {
        match ($f.number) {
            when 1 { $r.desc.name = descString($f, "FieldDescriptorProto.name", $owner); }
            when 3 { $r.desc.number = descInt($f, "FieldDescriptorProto.number", $owner); }
            when 4 { $r.label = descInt($f, "FieldDescriptorProto.label", $owner); }
            when 5 { $r.typeNumber = descInt($f, "FieldDescriptorProto.type", $owner); }
            when 6 { $r.desc.typeName = descString($f, "FieldDescriptorProto.type_name", $owner); }
            when 7 {
                $r.desc.defaultValue = descString($f, "FieldDescriptorProto.default_value", $owner);
            }
            when 8 {
                def packed as int init optionInt(
                    descBytes($f, "FieldDescriptorProto.options", $owner),
                    2,
                    "FieldOptions.packed",
                    $owner);
                $r.packedSet = $packed >= 0;
                $r.packedValue = $packed > 0;
            }
            when 9 { $r.oneofIndex = descInt($f, "FieldDescriptorProto.oneof_index", $owner); }
            when 10 { $r.desc.jsonName = descString($f, "FieldDescriptorProto.json_name", $owner); }
            when 17 {
                $r.proto3Optional = descInt($f, "FieldDescriptorProto.proto3_optional", $owner) !=
                    0;
            }
        }
    }
    if ($r.desc.jsonName == "") {
        $r.desc.jsonName = camelName($r.desc.name);
    }
    return $r;
}

/**
 * Read one EnumDescriptorProto.
 *
 * @param data {bytes} the EnumDescriptorProto
 * @param scope {string} the enclosing package or type
 * @param closed {bool} a proto2 enum
 * @param file {string} the file, for errors
 * @return {EnumDesc} the enum
 */
func readEnum(data as bytes, scope as string, closed as bool, file as string) as EnumDesc {
    def e as EnumDesc;
    $e.closed = $closed;
    for (def f in wire.decode($data)) {
        match ($f.number) {
            when 1 { $e.name = qualify($scope, descString($f, "EnumDescriptorProto.name", $file)); }
            when 2 {
                $e.values[] = readEnumValue(
                    descBytes($f, "EnumDescriptorProto.value", $file),
                    $file);
            }
        }
    }
    if (len($e.values) == 0) {
        fail("enum \"{$e.name}\" has no values", $file);
    }
    return $e;
}

/**
 * One EnumValueDescriptorProto.
 *
 * @param data {bytes} the EnumValueDescriptorProto
 * @param file {string} the file, for errors
 * @return {EnumValueDesc} the value
 */
func readEnumValue(data as bytes, file as string) as EnumValueDesc {
    def v as EnumValueDesc;
    for (def x in wire.decode($data)) {
        match ($x.number) {
            when 1 { $v.name = descString($x, "EnumValueDescriptorProto.name", $file); }
            when 2 { $v.number = descInt($x, "EnumValueDescriptorProto.number", $file); }
        }
    }
    return $v;
}

/**
 * The varint option `n` of an options message (MessageOptions,
 * FieldOptions); -1 when it is not set.
 *
 * @param data {bytes} the options message
 * @param n {int} the option's field number
 * @param what {string} the option, for errors
 * @param owner {string} where, for errors
 * @return {int} the last value, or -1
 */
func optionInt(data as bytes, n as int, what as string, owner as string) as int {
    def v as int init -1;
    for (def o in wire.decode($data)) {
        if ($o.number == $n) {
            $v = descInt($o, $what, $owner);
        }
    }
    return $v;
}

/**
 * The name (field 1) of a descriptor such as OneofDescriptorProto.
 *
 * @param data {bytes} the descriptor
 * @param what {string} the field, for errors
 * @param owner {string} where, for errors
 * @return {string} the name, "" when unset
 */
func nameOf(data as bytes, what as string, owner as string) as string {
    def name as string;
    for (def o in wire.decode($data)) {
        if ($o.number == 1) {
            $name = descString($o, $what, $owner);
        }
    }
    return $name;
}

/**
 * A field's type name, resolved: the full name without its leading dot for a
 * message, group or enum field, which must be in the set; "" for a scalar.
 *
 * @param f {FieldDesc} the field, its typeName as the descriptor wrote it
 * @param entries {map of string to bool} every message name
 * @param enums {map of string to EnumDesc} every enum
 * @param where {string} the field, for errors
 * @return {string} the resolved name
 */
func resolveType(
    f as FieldDesc,
    entries as map of string to bool,
    enums as map of string to EnumDesc,
    where as string) as string {
    if ($f.kind != "message" and $f.kind != "group" and $f.kind != "enum") {
        return "";
    }
    if (not strings.startsWith($f.typeName, ".")) {
        fail("type name \"{$f.typeName}\" is not fully qualified", $where);
    }
    def name as string init $f.typeName[1..];
    def known as bool init maps.has($entries, $name);
    def what as string init "message";
    if ($f.kind == "enum") {
        $known = maps.has($enums, $name);
        $what = "enum";
    }
    if (not $known) {
        fail(
            "{$what} type \"{$name}\" is not in the set (build it with --include_imports)",
            $where);
    }
    return $name;
}

/**
 * Resolve the gathered types into a Schema: type names, presence, packing,
 * oneofs, maps and the lookup tables.
 *
 * @param g {Gathered} every file's types
 * @return {Schema} the schema
 */
func resolve(g as Gathered) as Schema {
    def entries as map of string to bool;
    for (def m in $g.messages) {
        if (maps.has($entries, $m.name) or maps.has($g.enums, $m.name)) {
            fail("type \"{$m.name}\" is defined twice", $m.file);
        }
        $entries[$m.name] = $m.mapEntry;
    }
    def s as Schema;
    $s.files = $g.files;
    $s.enums = $g.enums;
    for (def m in $g.messages) {
        $s.messages[$m.name] = resolveMessage($m, $entries, $g.enums);
    }
    return $s;
}

/**
 * Refuse a map entry type that no map field could use.
 *
 * @param d {MessageDesc} the entry type, its fields resolved
 * @return {null} nothing
 */
func checkMapEntry(d as MessageDesc) as null {
    if (len($d.fields) != 2 or not maps.has($d.byNumber, 1) or not maps.has($d.byNumber, 2)) {
        fail("a map entry needs exactly the fields 1 (key) and 2 (value)", $d.name);
    }
    for (def f in $d.fields) {
        if ($f.repeated) {
            fail("a map entry's {$f.name} cannot be repeated", $d.name);
        }
    }
    def key as string init $d.fields[$d.byNumber[1]].kind;
    if (lists.contains(["double", "float", "enum", "bytes", "message", "group"], $key)) {
        fail("a map key cannot be of type {$key}", $d.name);
    }
}

/**
 * Resolve one message.
 *
 * @param m {RawMessage} the message as gathered
 * @param entries {map of string to bool} every message name -> whether it is a map entry
 * @param enums {map of string to EnumDesc} every enum
 * @return {MessageDesc} the resolved message
 */
func resolveMessage(
    m as RawMessage,
    entries as map of string to bool,
    enums as map of string to EnumDesc) as MessageDesc {
    def d as MessageDesc;
    $d.name = $m.name;
    $d.syntax = $m.syntax;
    $d.mapEntry = $m.mapEntry;
    def real as map of string to bool;
    def numbers as list of int;
    for (def r in $m.fields) {
        def f as FieldDesc init $r.desc;
        def where as string init $m.name + "." + $f.name;
        if ($r.typeNumber < 1 or $r.typeNumber >= len(TYPE_NAMES)) {
            fail("field has unknown type number {$r.typeNumber}", $where);
        }
        $f.kind = TYPE_NAMES[$r.typeNumber];
        if ($r.label < 1 or $r.label > 3) {
            fail("field has unknown label {$r.label}", $where);
        }
        if ($f.number < 1 or $f.number > 536870911) {
            fail("field number {$f.number} is out of range", $where);
        }
        $f.repeated = $r.label == 3;
        $f.required = $r.label == 2;
        $f.typeName = resolveType($f, $entries, $enums, $where);
        if ($r.oneofIndex >= 0) {
            if ($r.oneofIndex >= len($m.oneofs)) {
                fail("oneof index {$r.oneofIndex} is out of range", $where);
            }
            if (not $r.proto3Optional) {
                $f.oneof = $m.oneofs[$r.oneofIndex];
                $real[$f.oneof] = true;
            }
        }
        $f.presence = not $f.repeated and
            ($m.syntax == "proto2" or $f.kind == "message" or $f.kind == "group" or $r.oneofIndex >=
            0);
        if ($f.repeated and packable($f.kind)) {
            if ($r.packedSet) {
                $f.packed = $r.packedValue;
            } else {
                $f.packed = $m.syntax == "proto3";
            }
        }
        $f.isMap = $f.repeated and $f.kind == "message" and $entries[$f.typeName];
        if (maps.has($d.byNumber, $f.number)) {
            fail("field number {$f.number} is used twice", $where);
        }
        def at as int init len($d.fields);
        $d.byNumber[$f.number] = $at;
        if (not maps.has($d.byName, $f.jsonName)) {
            $d.byName[$f.jsonName] = $at;
        }
        if (not maps.has($d.byName, $f.name)) {
            $d.byName[$f.name] = $at;
        }
        $numbers[] = $f.number;
        $d.fields[] = $f;
    }
    if ($m.mapEntry) {
        checkMapEntry($d);
    }
    for (def o in $m.oneofs) {
        if (maps.has($real, $o)) {
            $d.oneofs[] = $o;
        }
    }
    for (def n in lists.sort($numbers)) {
        $d.order[] = $d.byNumber[$n];
    }
    return $d;
}
