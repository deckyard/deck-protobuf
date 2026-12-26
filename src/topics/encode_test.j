# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# protobuf - white-box tests for encoding ProtoJSON. Spliced into
# protobuf_test.j via include.

func base64Of(b as bytes) as string {
    return encoding.toText("base64", $b);
}

func testEncodeWritesProtocsBytes() {
    testing.assertEqual(base64Of(encode3("test.v1.Scalars", JSON_SCALARS)), WIRE_SCALARS);
    testing.assertEqual(base64Of(encode3("test.v1.Repeats", JSON_REPEATS)), WIRE_REPEATS);
    testing.assertEqual(base64Of(encode3("test.v1.Shape", JSON_SHAPE)), WIRE_SHAPE);
    testing.assertEqual(base64Of(encode2("legacy.Record", JSON_RECORD)), WIRE_RECORD);
}

func testEncodeTakesAJsonValue() {
    def v as json.Value init json.map({"x": 3, "y": 4});
    testing.assertEqual(
        encode(schema3(), "test.v1.Point", $v),
        wire.encode([wire.varintField(1, 3), wire.varintField(2, 4)]));
}

func testFieldsAreWrittenInNumberOrder() {
    testing.assertEqual(
        encode3("test.v1.Point", '{"caption": "c", "y": 2, "x": 1}'),
        wire.encode([wire.varintField(1, 1), wire.varintField(2, 2), wire.stringField(3, "c")]));
}

func testProtoNamesAreAcceptedToo() {
    testing.assertEqual(
        encode3("test.v1.Point", '{"label": "c"}'),
        encode3("test.v1.Point", '{"caption": "c"}'));
    testing.assertEqual(
        encode3("test.v1.Scalars", '{"f_int32": 1}'),
        encode3("test.v1.Scalars", '{"fInt32": 1}'));
}

func testDefaultsWithoutPresenceAreLeftOut() {
    testing.assertEqual(
        len(encode3(
            "test.v1.Scalars",
            '{"fInt32": 0, "fString": "", "fBool": false, "fBytes": "", "fDouble": 0, "fColor": ' +
                '"COLOR_UNSPECIFIED", "fInt64": "0"}')),
        0);
    testing.assertEqual(
        encode3("test.v1.Scalars", '{"fDouble": "-0"}'),
        wire.encode([wire.doubleField(1, -0.0)]));
    testing.assertEqual(
        encode3("test.v1.Shape", '{"weight": 0, "note": ""}'),
        wire.encode([wire.stringField(4, ""), wire.varintField(5, 0)]));
    testing.assertEqual(
        encode2("legacy.Record", '{"id": "", "count": 0}'),
        wire.encode([wire.stringField(1, ""), wire.varintField(2, 0)]));
}

func testNullIsAnAbsentField() {
    testing.assertEqual(
        len(encode3(
            "test.v1.Shape",
            '{"name": null, "origin": null, "tags": null, "radius": null, "center": {}}')),
        2);
    testing.assertEqual(len(encode3("test.v1.Repeats", '{"ints": null}')), 0);
}

func testIntegersComeAsNumbersOrStrings() {
    def want as bytes init wire.encode([wire.varintField(3, 100), wire.varintField(4, 7)]);
    testing.assertEqual(encode3("test.v1.Scalars", '{"fInt32": "100", "fInt64": 7}'), $want);
    testing.assertEqual(encode3("test.v1.Scalars", '{"fInt32": 1e2, "fInt64": "7.0"}'), $want);
    testing.assertEqual(
        encode3("test.v1.Scalars", '{"fUint64": 18446744073709551615}'),
        wire.encode([wire.varintField(6, -1)]));
}

func testBytesTakeEitherBase64() {
    def want as bytes init wire.encode([wire.bytesField(15, bytesOf([251, 255]))]);
    testing.assertEqual(encode3("test.v1.Scalars", '{"fBytes": "+/8="}'), $want);
    testing.assertEqual(encode3("test.v1.Scalars", '{"fBytes": "-_8"}'), $want);
}

func testEnumsComeAsNamesOrNumbers() {
    testing.assertEqual(
        encode3("test.v1.Scalars", '{"fColor": 2}'),
        encode3("test.v1.Scalars", '{"fColor": "COLOR_GREEN"}'));
    testing.assertEqual(
        encode3("test.v1.Scalars", '{"fColor": 77}'),
        wire.encode([wire.varintField(16, 77)]));
    testing.assertEqual(
        encode2("legacy.Record", '{"id": "r", "level": 2}'),
        encode2("legacy.Record", '{"id": "r", "level": "HIGH"}'));
}

func testPackingFollowsTheSchema() {
    testing.assertEqual(
        encode3("test.v1.Repeats", '{"zigs": [-1, 1]}'),
        encode3("test.v1.Repeats", '{"zigs": ["-1", "1"]}'));
    testing.assertEqual(
        encode3("test.v1.Repeats", '{"zigs": [-1, 1]}'),
        wire.encode([wire.packedField("sint64", 11, [-1, 1])]));
    testing.assertEqual(
        encode3("test.v1.Repeats", '{"ints": [1.0, "2"]}'),
        wire.encode([wire.packedField("int32", 1, [1, 2])]));
    testing.assertEqual(
        encode3("test.v1.Repeats", '{"ints": [1, 2], "loose": [3, 4]}'),
        wire.encode([
            wire.packedField("int32", 1, [1, 2]),
            wire.varintField(2, 3),
            wire.varintField(2, 4)
        ]));
    testing.assertEqual(
        encode3("test.v1.Repeats", '{"flags": [true, false], "ints": []}'),
        wire.encode([wire.packedField("bool", 9, [true, false])]));
    testing.assertEqual(
        encode3("test.v1.Repeats", '{"doubles": ["NaN", 1]}'),
        wire.encode([wire.packedField("sfixed64", 3, [DOUBLE_NAN, float64Bits(1.0)])]));
}

func testMapsWriteOneEntryPerKeyInObjectOrder() {
    def want as bytes init wire.encode([
        wire.messageField(7, [wire.stringField(1, "b"), wire.varintField(2, 0)]),
        wire.messageField(7, [wire.stringField(1, "a"), wire.varintField(2, 1)]),
        wire.messageField(8, [wire.varintField(1, -3), wire.messageField(2, [])]),
        wire.messageField(9, [wire.boolField(1, true), wire.stringField(2, "")]),
        wire.messageField(10, [wire.varintField(1, 4294967295), wire.varintField(2, 1)])
    ]);
    testing.assertEqual(
        encode3(
            "test.v1.Shape",
            '{"tags": {"b": 0, "a": 1}, "byId": {"-3": {}}, "byFlag": {"true": ""}, "colors": ' +
                '{"4294967295": "COLOR_RED"}}'),
        $want);
}

func testEncodeRefusesWhatDoesNotFit() {
    for (def c in [
        ["test.v1.Point", '[]'],
        ["test.v1.Point", '{"z": 1}'],
        ["test.v1.Point", '{"label": "a", "caption": "b"}'],
        ["test.v1.Point", '{"x": "one"}'],
        ["test.v1.Point", '{"x": 1.5}'],
        ["test.v1.Point", '{"x": 2147483648}'],
        ["test.v1.Point", '{"caption": 5}'],
        ["test.v1.Shape", '{"radius": 1, "note": "x"}'],
        ["test.v1.Shape", '{"center": {}, "radius": 1}'],
        ["test.v1.Shape", '{"origin": 5}'],
        ["test.v1.Shape", '{"tags": []}'],
        ["test.v1.Shape", '{"tags": {"a": null}}'],
        ["test.v1.Shape", '{"tags": {"a": "1x"}}'],
        ["test.v1.Shape", '{"byId": {"x": {}}}'],
        ["test.v1.Shape", '{"byId": {"1.0": {}}}'],
        ["test.v1.Shape", '{"byId": {"1e2": {}}}'],
        ["test.v1.Shape", '{"byFlag": {"yes": ""}}'],
        ["test.v1.Shape", '{"colors": {"-1": 1}}'],
        ["test.v1.Scalars", '{"fBool": "true"}'],
        ["test.v1.Scalars", '{"fBool": 1}'],
        ["test.v1.Scalars", '{"fUint32": -1}'],
        ["test.v1.Scalars", '{"fUint64": "18446744073709551616"}'],
        ["test.v1.Scalars", '{"fFloat": 1e39}'],
        ["test.v1.Scalars", '{"fBytes": "A"}'],
        ["test.v1.Scalars", '{"fBytes": 5}'],
        ["test.v1.Scalars", '{"fColor": "COLOR_BLUE"}'],
        ["test.v1.Scalars", '{"fColor": true}'],
        ["test.v1.Scalars", '{"fColor": 2147483648}'],
        ["test.v1.Repeats", '{"ints": 5}'],
        ["test.v1.Repeats", '{"ints": [1, 2147483648]}'],
        ["test.v1.Repeats", '{"zigs": [1, 9223372036854775808]}'],
        ["test.v1.Repeats", '{"ints": [1, null]}'],
        ["test.v1.Repeats", '{"names": [null]}'],
        ["test.v1.Repeats", '{"flags": [1]}'],
        ["test.v1.Repeats", '{"points": [5]}'],
        ["test.v1.Nope", '{}']
    ]) {
        testing.assertThrowsArgs("encode3", $c, ERROR_KIND);
    }
}

func testProto2RulesHoldOnEncode() {
    testing.assertThrowsArgs("encode2", ["legacy.Record", '{}'], ERROR_KIND);
    testing.assertThrowsArgs("encode2", ["legacy.Record", '{"id": "r", "inner": {}}'], ERROR_KIND);
    testing.assertThrowsArgs("encode2", ["legacy.Record", '{"id": "r", "level": 9}'], ERROR_KIND);
    testing.assertThrowsArgs(
        "encode2",
        ["legacy.Record", '{"id": "r", "levels": [1, 9]}'],
        ERROR_KIND);
}

func testTheErrorPathNamesTheField() {
    try {
        encode3("test.v1.Shape", '{"byId": {"4": {"x": "no"}}}');
    } catch (e) {
        def se as SchemaError init $e;
        testing.assertEqual($se.path, 'test.v1.Shape.by_id["4"].x');
        testing.assertEqual($se.kind, ERROR_KIND);
        testing.assertTrue(strings.startsWith($se.message, "protobuf: "));
        return;
    }
    testing.assertTrue(false);
}

func testMalformedJsonTextKeepsItsKind() {
    testing.assertThrowsArgs("encode3", ["test.v1.Point", '{"x": 1'], "json");
    testing.assertThrowsArgs("encode3", ["test.v1.Point", '{"x": 1, "x": 2}'], "json");
}

func encodeNested(depth as int, limit as int) as bytes {
    def v as json.Value init json.map({"name": "n"});
    for (def i in 1..$depth) {
        $v = json.set(json.map(), "/child", $v);
    }
    def o as Options init options();
    $o.maxDepth = $limit;
    return encode(schema3(), "test.v1.Node", $v, $o);
}

func testEncodeNestingIsBounded() {
    def back as json.Value init decode(schema3(), "test.v1.Node", encodeNested(10, 10));
    testing.assertEqual(
        json.asString($back, "/child/child/child/child/child/child/child/child/child/name"),
        "n");
    testing.assertThrowsArgs("encodeNested", [11, 10], "limit");
    testing.assertThrowsArgs("encodeNested", [1, -5], ERROR_KIND);
}

func testEncodeWithIsEncode() {
    def v as json.Value init json.map({"x": 3});
    testing.assertEqual(
        encodeWith(schema3(), "test.v1.Point", $v, Options{}),
        encode(schema3(), "test.v1.Point", $v));
}

func testRoundTripsAreStable() {
    for (def c in [
        ["test.v1.Scalars", JSON_SCALARS],
        ["test.v1.Repeats", JSON_REPEATS],
        ["test.v1.Shape", JSON_SHAPE]
    ]) {
        testing.assertEqual(roundTrip3($c[0], $c[1]), $c[1]);
    }
}
