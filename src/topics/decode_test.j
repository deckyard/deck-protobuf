# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# protobuf - white-box tests for decoding to ProtoJSON. The expected texts
# are protoc's samples (testdata/*.txtpb) in ProtoJSON. Spliced into
# protobuf_test.j via include.

def const JSON_SCALARS as string init '{"fDouble":"NaN","fFloat":"-Infinity",' +
    '"fInt32":-2147483648,"fInt64":"-9223372036854775808","fUint32":4294967295,' +
    '"fUint64":"18446744073709551615","fSint32":-2147483648,"fSint64":"9223372036854775807",' +
    '"fFixed32":4294967295,"fFixed64":"9223372036854775808","fSfixed32":-2147483648,' +
    '"fSfixed64":"-1","fBool":true,"fString":"Grüße, \"proto\"","fBytes":"AP/+",' +
    '"fColor":"COLOR_RED"}';
def const JSON_REPEATS as string init '{"ints":[1,-1,300],"loose":[5,-6],"doubles":[0.5,-2.25,' +
    '"Infinity"],"bigs":["0","18446744073709551615"],"names":["a",""],"blobs":["AQI=",""],' +
    '"colors":["COLOR_RED","COLOR_UNSPECIFIED"],"points":[{"x":1},{}],"flags":[true,false,true],' +
    '"floats":[0.1,3.4028235e+38],"zigs":["-1","1","-9223372036854775808"]}';
def const JSON_SHAPE as string init '{"name":"circle","radius":2.5,"weight":0,"origin":{"x":7,' +
    '"y":-7,"caption":"o"},"tags":{"a":1,"b":0},"byId":{"-3":{},"10":{"x":1}},' +
    '"byFlag":{"false":"no","true":"yes"},"colors":{"2":"COLOR_GREEN","9":"COLOR_UNSPECIFIED"}}';
def const JSON_RECORD as string init '{"id":"r1","count":0,"packedInts":[1,2],"plainInts":[3,4],' +
    '"levels":["LOW","HIGH"],"inner":{"a":5}}';

func options() as Options {
    return Options{emitDefaults: false, enumsAsInts: false, protoNames: false, maxDepth: 0};
}

func testDecodeMatchesProtocsSamples() {
    testing.assertEqual(decode3("test.v1.Scalars", WIRE_SCALARS), JSON_SCALARS);
    testing.assertEqual(decode3("test.v1.Repeats", WIRE_REPEATS), JSON_REPEATS);
    testing.assertEqual(decode3("test.v1.Shape", WIRE_SHAPE), JSON_SHAPE);
    testing.assertEqual(decode2("legacy.Record", WIRE_RECORD), JSON_RECORD);
}

func testDecodeReturnsAJsonValue() {
    def v as json.Value init decode(schema3(), "test.v1.Shape", unbase64(WIRE_SHAPE));
    testing.assertEqual(json.asFloat($v, "/radius"), 2.5);
    testing.assertEqual(json.asString($v, "/colors/2"), "COLOR_GREEN");
}

func testAnEmptyMessageIsAnEmptyObject() {
    testing.assertEqual(decode3("test.v1.Scalars", ""), '{}');
    testing.assertEqual(decode3("test.v1.Repeats", ""), '{}');
}

func testEmitDefaultsWritesFieldsWithoutPresence() {
    def o as Options init options();
    $o.emitDefaults = true;
    def v as json.Value init decode(schema3(), "test.v1.Scalars", binary.make(0), $o);
    testing.assertEqual(
        json.encode($v),
        '{"fDouble":0.0,"fFloat":0.0,"fInt32":0,"fInt64":"0","fUint32":0,"fUint64":"0",' +
            '"fSint32":0,"fSint64":"0","fFixed32":0,"fFixed64":"0","fSfixed32":0,"fSfixed64":"0",' +
            '"fBool":false,"fString":"","fBytes":"","fColor":"COLOR_UNSPECIFIED"}');
    def shape as json.Value init decode(schema3(), "test.v1.Shape", binary.make(0), $o);
    testing.assertEqual(
        json.encode($shape),
        '{"name":"","tags":{},"byId":{},"byFlag":{},"colors":{}}');
    def r as json.Value init decode(
        schema3(),
        "test.v1.Repeats",
        wire.encode([wire.varintField(1, 0)]),
        $o);
    testing.assertEqual(json.encode(json.get($r, "/ints")), "[0]");
    testing.assertEqual(json.encode(json.get($r, "/points")), "[]");
}

func testEnumsAsIntsAndProtoNames() {
    def o as Options init options();
    $o.enumsAsInts = true;
    $o.protoNames = true;
    def v as json.Value init decode(schema3(), "test.v1.Shape", unbase64(WIRE_SHAPE), $o);
    testing.assertEqual(json.encode(json.get($v, "/colors")), '{"2":2,"9":0}');
    testing.assertEqual(json.encode(json.get($v, "/origin")), '{"x":7,"y":-7,"label":"o"}');
    testing.assertTrue(json.has($v, "/by_id"));
}

func testImplicitDefaultsOnTheWireAreLeftOut() {
    def data as string init wireText([
        wire.varintField(3, 0),
        wire.stringField(14, ""),
        wire.doubleField(1, 0.0),
        wire.varintField(16, 0)
    ]);
    testing.assertEqual(decode3("test.v1.Scalars", $data), '{}');
    testing.assertEqual(
        decode3("test.v1.Scalars", wireText([wire.doubleField(1, -0.0)])),
        '{"fDouble":-0.0}');
}

func testUnknownFieldsAreDropped() {
    def data as string init wireText([
        wire.varintField(1, 2),
        wire.stringField(99, "later"),
        wire.fixed32Field(100, 1)
    ]);
    testing.assertEqual(decode3("test.v1.Point", $data), '{"x":2}');
}

func testTheLastScalarWinsAndMessagesMerge() {
    def data as string init wireText([
        wire.varintField(5, 1),
        wire.varintField(5, 9),
        wire.messageField(6, [wire.varintField(1, 4), wire.stringField(3, "a")]),
        wire.messageField(6, [wire.varintField(2, 5), wire.stringField(3, "b")])
    ]);
    testing.assertEqual(
        decode3("test.v1.Shape", wireText([wire.stringField(1, "a"), wire.stringField(1, "b")])),
        '{"name":"b"}');
    testing.assertEqual(
        decode3("test.v1.Shape", $data),
        '{"weight":9,"origin":{"x":4,"y":5,"caption":"b"}}');
}

func testTheLastOneofMemberWins() {
    def data as string init wireText([
        wire.messageField(2, [wire.varintField(1, 1)]),
        wire.doubleField(3, 1.5)
    ]);
    testing.assertEqual(decode3("test.v1.Shape", $data), '{"radius":1.5}');
    def back as string init wireText([wire.doubleField(3, 1.5), wire.stringField(4, "")]);
    testing.assertEqual(decode3("test.v1.Shape", $back), '{"note":""}');
}

func testAnotherOneofMemberClearsTheEarlierOnes() {
    def data as string init wireText([
        wire.messageField(2, [wire.varintField(1, 1)]),
        wire.doubleField(3, 1.5),
        wire.messageField(2, [wire.varintField(2, 2)])
    ]);
    testing.assertEqual(decode3("test.v1.Shape", $data), '{"center":{"y":2}}');
    def unknown as string init wireText([wire.varintField(2, 5), wire.varintField(3, 9)]);
    testing.assertEqual(decode2("legacy.Picks", $unknown), '{"number":5}');
}

func testPackedAndUnpackedRepeatedFieldsMix() {
    def data as string init wireText([
        wire.varintField(1, 7),
        wire.packedField("int32", 1, [8, 9]),
        wire.packedField("int32", 2, [1, 2]),
        wire.varintField(2, 3)
    ]);
    testing.assertEqual(decode3("test.v1.Repeats", $data), '{"ints":[7,8,9],"loose":[1,2,3]}');
}

func testMapEntriesTakeDefaultsAndTheLastKeyWins() {
    def data as string init wireText([
        wire.messageField(7, [wire.stringField(1, "k"), wire.varintField(2, 1)]),
        wire.messageField(7, [wire.varintField(2, 4)]),
        wire.messageField(7, [wire.stringField(1, "k"), wire.varintField(2, 2)]),
        wire.messageField(8, [wire.varintField(1, 5)])
    ]);
    testing.assertEqual(decode3("test.v1.Shape", $data), '{"tags":{"":4,"k":2},"byId":{"5":{}}}');
}

func testIntegerMapKeysSortByValue() {
    def data as string init wireText([
        wire.messageField(8, [wire.varintField(1, 10)]),
        wire.messageField(8, [wire.varintField(1, -2)]),
        wire.messageField(8, [wire.varintField(1, 9)])
    ]);
    testing.assertEqual(decode3("test.v1.Shape", $data), '{"byId":{"-2":{},"9":{},"10":{}}}');
}

func testOpenEnumsKeepUnknownNumbers() {
    testing.assertEqual(
        decode3("test.v1.Scalars", wireText([wire.varintField(16, 42)])),
        '{"fColor":42}');
    testing.assertEqual(
        decode3("test.v1.Repeats", wireText([wire.packedField("enum", 7, [1, 42])])),
        '{"colors":["COLOR_RED",42]}');
}

func testClosedEnumsDropUnknownNumbers() {
    def base as list of wire.Field init [wire.stringField(1, "r")];
    def one as list of wire.Field init $base;
    $one[] = wire.varintField(3, 1);
    $one[] = wire.varintField(3, 9);
    testing.assertEqual(decode2("legacy.Record", wireText($one)), '{"id":"r","level":"LOW"}');
    def many as list of wire.Field init $base;
    $many[] = wire.varintField(6, 9);
    $many[] = wire.varintField(6, 2);
    testing.assertEqual(decode2("legacy.Record", wireText($many)), '{"id":"r","levels":["HIGH"]}');
}

func testAnUnknownClosedEnumLeavesTheMapEntryBefore() {
    def data as string init wireText([
        wire.messageField(4, [wire.stringField(1, "k"), wire.varintField(2, 1)]),
        wire.messageField(4, [wire.stringField(1, "k"), wire.varintField(2, 9)]),
        wire.messageField(4, [wire.stringField(1, "n"), wire.varintField(2, 9)])
    ]);
    testing.assertEqual(decode2("legacy.Picks", $data), '{"shades":{"k":"DARK"}}');
}

func testRequiredFieldsMustBeThere() {
    testing.assertThrowsArgs("decode2", ["legacy.Record", ""], ERROR_KIND);
    def inner as string init wireText([wire.stringField(1, "r"), wire.messageField(7, [])]);
    testing.assertThrowsArgs("decode2", ["legacy.Record", $inner], ERROR_KIND);
}

func testTheRequiredErrorNamesThePath() {
    try {
        decode2("legacy.Record", wireText([wire.stringField(1, "r"), wire.messageField(7, [])]));
    } catch (e) {
        def se as SchemaError init $e;
        testing.assertEqual($se.path, "legacy.Record.inner.a");
        return;
    }
    testing.assertTrue(false);
}

func testWrongWireTypesAreRefused() {
    for (def data in [
        wireText([wire.stringField(3, "x")]),
        wireText([wire.varintField(14, 1)]),
        wireText([wire.fixed32Field(1, 1)]),
        wireText([wire.fixed64Field(3, 1)])
    ]) {
        testing.assertThrowsArgs("decode3", ["test.v1.Scalars", $data], ERROR_KIND);
    }
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Shape", wireText([wire.varintField(6, 1)])],
        ERROR_KIND);
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Shape", wireText([wire.varintField(7, 1)])],
        ERROR_KIND);
}

func testMalformedWireDataKeepsCoresKind() {
    testing.assertThrowsArgs("decode3", ["test.v1.Scalars", "CA=="], "protobuf");
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Scalars", wireText([wire.bytesField(14, bytesOf([255]))])],
        "protobuf");
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Scalars", wireText([wire.varintField(3, 5000000000)])],
        "protobuf");
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Scalars", wireText([wire.varintField(13, 2)])],
        "protobuf");
}

func nested(depth as int) as bytes {
    def data as bytes;
    for (def i in 0..$depth) {
        $data = wire.encode([wire.stringField(1, "n"), wire.bytesField(2, $data)]);
    }
    return $data;
}

func decodeNested(depth as int, limit as int) as json.Value {
    def o as Options init options();
    $o.maxDepth = $limit;
    return decode(schema3(), "test.v1.Node", nested($depth), $o);
}

func testNestingIsBounded() {
    testing.assertEqual(
        json.asString(decodeNested(9, 10), "/child/child/child/child/child/child/child/child/name"),
        "n");
    testing.assertThrowsArgs("decodeNested", [10, 10], "limit");
    testing.assertThrowsArgs("decodeNested", [5, -1], ERROR_KIND);
}

func testTheDefaultNestingLimitHolds() {
    def top as int init depthLimit(options());
    testing.assertEqual(json.typeOf(decodeNested($top - 1, 0)), "map");
    testing.assertThrowsArgs("decodeNested", [$top, 0], "limit");
}

func decodeCapped(typeName as string, data as string, max as int) as string {
    def o as Options init options();
    $o.maxElements = $max;
    return json.encode(decode(schema3(), $typeName, unbase64($data), $o));
}

func testElementsAreCountedOverTheWholeMessage() {
    def cases as list of list of string init [
        # three values each: packed, one per field, strings, map entries, nested lists
        ["test.v1.Repeats", wireText([wire.packedField("bool", 9, [true, false, true])])],
        [
            "test.v1.Repeats",
            wireText([wire.packedField("int32", 1, [1, 2]), wire.varintField(1, 3)])
        ],
        ["test.v1.Repeats", wireText([wire.packedField("double", 3, [0.5, 1.5, 2.5])])],
        [
            "test.v1.Repeats",
            wireText([
                wire.stringField(5, "a"),
                wire.bytesField(6, binary.make(1)),
                wire.packedField("sint64", 11, [4])
            ])
        ],
        [
            "test.v1.Shape",
            wireText([
                wire.messageField(7, [wire.stringField(1, "a")]),
                wire.messageField(7, [wire.stringField(1, "b")]),
                wire.messageField(8, [wire.varintField(1, 1)])
            ])
        ],
        [
            "test.v1.Node",
            wireText([
                wire.messageField(3, [wire.messageField(3, [wire.stringField(1, "in")])]),
                wire.messageField(3, [wire.stringField(1, "b")])
            ])
        ]
    ];
    for (def c in $cases) {
        testing.assertEqual(decodeCapped($c[0], $c[1], 3), decode3($c[0], $c[1]));
        testing.assertThrowsArgs("decodeCapped", [$c[0], $c[1], 2], "limit");
    }
    testing.assertThrowsArgs("decodeCapped", ["test.v1.Point", "", -1], ERROR_KIND);
    # one call's count does not reach the next
    testing.assertEqual(elementLimit(options()), MAX_ELEMENTS);
}

func testRepeatedNumbersMixNamesAndNumbers() {
    def o as Options init options();
    def data as bytes init wire.encode([
        wire.packedField("enum", 7, [1, 42, 0]),
        wire.packedField("double", 3, [0.5]),
        wire.packedField("sfixed64", 3, [DOUBLE_NAN, float64Bits(-0.0)]),
        wire.packedField("fixed32", 10, [FLOAT_INF, float32Bits(0.1)])
    ]);
    testing.assertEqual(
        json.encode(decode(schema3(), "test.v1.Repeats", $data, $o)),
        '{"doubles":[0.5,"NaN",-0.0],"colors":["COLOR_RED",42,"COLOR_UNSPECIFIED"],' +
            '"floats":["Infinity",0.1]}');
    $o.enumsAsInts = true;
    testing.assertEqual(
        json.encode(json.get(decode(schema3(), "test.v1.Repeats", $data, $o), "/colors")),
        "[1,42,0]");
}

func testToJsonIsCompactText() {
    testing.assertEqual(
        toJson(
            schema3(),
            "test.v1.Point",
            wire.encode([wire.varintField(1, 3), wire.varintField(2, 4)])),
        '{"x":3,"y":4}');
}
