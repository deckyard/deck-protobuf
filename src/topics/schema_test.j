# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# protobuf - white-box tests for reading descriptor sets. Spliced into
# protobuf_test.j via include.

func fieldNamed(md as MessageDesc, name as string) as FieldDesc {
    return $md.fields[$md.byName[$name]];
}

func testLoadReadsEveryFileOfTheSet() {
    def s as Schema init schema3();
    testing.assertEqual(lists.last($s.files), "test3.proto");
    testing.assertContains($s.files, "google/protobuf/timestamp.proto");
    testing.assertEqual(len(messageNames($s)), 23);
    testing.assertContains(messageNames($s), "test.v1.Shape");
    testing.assertEqual(enumNames($s), ["google.protobuf.NullValue", "test.v1.Color"]);
    def c as EnumDesc init enumType($s, "test.v1.Color");
    testing.assertFalse($c.closed);
    testing.assertEqual($c.values[2], EnumValueDesc{name: "COLOR_GREEN", number: 2});
}

func testMapEntryTypesAreLeftOutOfTheNames() {
    def s as Schema init schema3();
    testing.assertTrue(maps.has($s.messages, "test.v1.Shape.TagsEntry"));
    testing.assertTrue($s.messages["test.v1.Shape.TagsEntry"].mapEntry);
    testing.assertFalse(lists.contains(messageNames($s), "test.v1.Shape.TagsEntry"));
}

func testProto3FieldsGetPresencePackingOneofsAndMaps() {
    def md as MessageDesc init messageType(schema3(), "test.v1.Shape");
    testing.assertEqual($md.syntax, "proto3");
    testing.assertEqual($md.oneofs, ["kind"]);
    def name as FieldDesc init fieldNamed($md, "name");
    testing.assertFalse($name.presence);
    testing.assertEqual($name.oneof, "");
    def radius as FieldDesc init fieldNamed($md, "radius");
    testing.assertEqual($radius.oneof, "kind");
    testing.assertTrue($radius.presence);
    def weight as FieldDesc init fieldNamed($md, "weight");
    testing.assertTrue($weight.presence);
    testing.assertEqual($weight.oneof, "");
    def origin as FieldDesc init fieldNamed($md, "origin");
    testing.assertTrue($origin.presence);
    testing.assertEqual($origin.typeName, "test.v1.Point");
    def byId as FieldDesc init fieldNamed($md, "byId");
    testing.assertTrue($byId.isMap);
    testing.assertTrue($byId.repeated);
    testing.assertEqual($byId.name, "by_id");
    testing.assertEqual(fieldNamed($md, "by_id").number, 8);
    def r as MessageDesc init messageType(schema3(), "test.v1.Repeats");
    testing.assertTrue(fieldNamed($r, "ints").packed);
    testing.assertFalse(fieldNamed($r, "loose").packed);
    testing.assertFalse(fieldNamed($r, "names").packed);
    testing.assertFalse(fieldNamed($r, "points").packed);
    def p as MessageDesc init messageType(schema3(), "test.v1.Point");
    testing.assertEqual(fieldNamed($p, "label").jsonName, "caption");
    testing.assertEqual(fieldNamed($p, "caption").name, "label");
}

func testFieldOrderIsByNumber() {
    def md as MessageDesc init messageType(schema3(), "test.v1.Scalars");
    def numbers as list of int;
    for (def at in $md.order) {
        $numbers[] = $md.fields[$at].number;
    }
    testing.assertEqual($numbers, 1..17);
}

func testProto2FieldsKeepRequiredDefaultsAndClosedEnums() {
    def s as Schema init schema2();
    def md as MessageDesc init messageType($s, "legacy.Record");
    testing.assertEqual($md.syntax, "proto2");
    def id as FieldDesc init fieldNamed($md, "id");
    testing.assertTrue($id.required);
    testing.assertTrue($id.presence);
    def count as FieldDesc init fieldNamed($md, "count");
    testing.assertFalse($count.required);
    testing.assertTrue($count.presence);
    testing.assertEqual($count.defaultValue, "7");
    testing.assertEqual(fieldNamed($md, "level").defaultValue, "HIGH");
    testing.assertTrue(fieldNamed($md, "packedInts").packed);
    testing.assertFalse(fieldNamed($md, "plainInts").packed);
    testing.assertTrue(enumType($s, "legacy.Level").closed);
    testing.assertEqual(fieldNamed($md, "inner").typeName, "legacy.Record.Inner");
}

func loadText(text as string) as Schema {
    return loadDescriptorSet(unbase64($text));
}

func loadTwice() as Schema {
    return loadDescriptorSet(binary.concat(unbase64(SET_LEGACY2), unbase64(SET_LEGACY2)));
}

func testLoadRefusesWhatItCannotUse() {
    testing.assertThrowsArgs("loadText", [SET_EDITIONS], ERROR_KIND);
    testing.assertThrowsArgs("loadText", [SET_TEST3_BARE], ERROR_KIND);
    testing.assertThrows("loadTwice", ERROR_KIND);
    testing.assertThrowsArgs("loadText", [wireText([wire.varintField(1, 5)])], ERROR_KIND);
    testing.assertThrowsArgs("loadText", ["/w=="], "protobuf");
}

# A set of one file: message t.M with a repeated field of its map entry type
# t.M.E, which has these fields as [number, label, type].
func entrySet(fields as list of list of int) as string {
    def entry as list of wire.Field init [wire.stringField(1, "E")];
    for (def f in $fields) {
        $entry[] = wire.messageField(
            2,
            [
                wire.stringField(1, "f" + convert.toString($f[0])),
                wire.varintField(3, $f[0]),
                wire.varintField(4, $f[1]),
                wire.varintField(5, $f[2])
            ]);
    }
    $entry[] = wire.messageField(7, [wire.boolField(7, true)]);
    return wireText([
        wire.messageField(
            1,
            [
                wire.stringField(1, "t.proto"),
                wire.stringField(2, "t"),
                wire.messageField(
                    4,
                    [
                        wire.stringField(1, "M"),
                        wire.messageField(
                            2,
                            [
                                wire.stringField(1, "m"),
                                wire.varintField(3, 1),
                                wire.varintField(4, 3),
                                wire.varintField(5, 11),
                                wire.stringField(6, ".t.M.E")
                            ]),
                        wire.messageField(3, $entry)
                    ]),
                wire.stringField(12, "proto3")
            ])
    ]);
}

func testMapEntriesNeedAKeyAndAValue() {
    # type 5 is int32, 9 string, 1 double, 12 bytes; label 1 optional, 3 repeated
    def s as Schema init loadText(entrySet([[1, 1, 9], [2, 1, 5]]));
    testing.assertTrue(fieldNamed(messageType($s, "t.M"), "m").isMap);
    def bad as list of list of list of int init [
        [],
        [[1, 1, 9]],
        [[1, 1, 9], [3, 1, 5]],
        [[1, 1, 9], [2, 1, 5], [3, 1, 5]],
        [[1, 1, 9], [2, 3, 5]],
        [[1, 3, 9], [2, 1, 5]],
        [[1, 1, 1], [2, 1, 5]],
        [[1, 1, 12], [2, 1, 5]]
    ];
    for (def fields in $bad) {
        testing.assertThrowsArgs("loadText", [entrySet($fields)], ERROR_KIND);
    }
}

func testEditionsRefusalNamesTheFile() {
    try {
        loadText(SET_EDITIONS);
    } catch (e) {
        def se as SchemaError init $e;
        testing.assertEqual($se.path, "editions.proto");
        testing.assertContains($se.message, "editions");
        return;
    }
    testing.assertTrue(false);
}

func testAnEmptySetIsAnEmptySchema() {
    def s as Schema init loadDescriptorSet(binary.make(0));
    testing.assertEqual(messageNames($s), []);
    testing.assertEqual($s.files, []);
}

func testGroupsLoadButAreRefusedWhereUsed() {
    def s as Schema init loadText(SET_GROUPS2);
    testing.assertEqual(
        fieldNamed(messageType($s, "legacy.groups.WithGroup"), "item").kind,
        "group");
    testing.assertEqual(
        json.encode(decode($s, "legacy.groups.Plain", wire.encode([wire.varintField(1, 3)]))),
        '{"id":3}');
    testing.assertThrowsArgs("decodeGroup", [], ERROR_KIND);
}

func decodeGroup() as json.Value {
    return decode(loadText(SET_GROUPS2), "legacy.groups.WithGroup", binary.make(0));
}

func testLookupsRefuseUnknownNames() {
    testing.assertThrowsArgs("messageType", [schema3(), "test.v1.Nope"], ERROR_KIND);
    testing.assertThrowsArgs("messageType", [schema3(), ".test.v1.Shape"], ERROR_KIND);
    testing.assertThrowsArgs("enumType", [schema3(), "test.v1.Shape"], ERROR_KIND);
}
