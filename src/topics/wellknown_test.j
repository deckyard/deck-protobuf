# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# protobuf - white-box tests for the well-known types. Spliced into
# protobuf_test.j via include.

def const JSON_KNOWN as string init '{"at":"2023-11-14T22:13:20.123Z","took":"-1.500s",' +
    '"meta":{"list":["x",null],"n":1.5,"obj":{"k":"v"},"ok":true},"anyValue":"hi","list":[2.0,' +
    'false],"payload":{"@type":"type.googleapis.com/test.v1.Point","x":1,"y":2},"mask":"fDouble,' +
    'origin.label","maybeInt":0,"maybeText":"t","maybeBig":"-5","maybeFlag":false,' +
    '"maybeBytes":"AQ==","maybeDouble":0.25,"maybeUbig":"18446744073709551615","nothing":{},' +
    '"times":["0001-01-01T00:00:00Z","9999-12-31T23:59:59.999999999Z"],"maybeFloat":1.1,' +
    '"maybeUint":4294967295}';

func testWellKnownTypesMatchProtocsSample() {
    testing.assertEqual(decode3("test.v1.Known", WIRE_KNOWN), JSON_KNOWN);
    testing.assertEqual(roundTrip3("test.v1.Known", JSON_KNOWN), JSON_KNOWN);
}

func testWellKnownTypesEncodeAsProtocDoes() {
    def s as Schema init schema3();
    def known as list of wire.Field init wire.decode(fromJson($s, "test.v1.Known", JSON_KNOWN));
    def theirs as list of wire.Field init wire.decode(unbase64(WIRE_KNOWN));
    testing.assertEqual(len($known), len($theirs));
    for (def i in 0..len($known)) {
        if ($known[$i].number != 3) {
            testing.assertEqual($known[$i], $theirs[$i]);
        }
    }
}

func testTimestampsFormatWithZeroThreeSixOrNineDigits() {
    for (def c in [
        [0, 0, "1970-01-01T00:00:00Z"],
        [1, 500000000, "1970-01-01T00:00:01.500Z"],
        [-1, 999000, "1969-12-31T23:59:59.000999Z"],
        [951782400, 1, "2000-02-29T00:00:00.000000001Z"],
        [TIMESTAMP_MIN, 0, "0001-01-01T00:00:00Z"]
    ]) {
        testing.assertEqual(timestampText($c[0], $c[1], ""), $c[2]);
    }
    testing.assertThrowsArgs("timestampText", [TIMESTAMP_MAX + 1, 0, ""], ERROR_KIND);
    testing.assertThrowsArgs("timestampText", [0, -1, ""], ERROR_KIND);
    testing.assertThrowsArgs("timestampText", [0, 1000000000, ""], ERROR_KIND);
}

func testTimestampsParseOffsetsAndFractions() {
    testing.assertEqual(parseTimestamp("1970-01-01T01:00:00+01:00", ""), [0, 0]);
    testing.assertEqual(parseTimestamp("1969-12-31T19:00:00.5-05:00", ""), [0, 500000000]);
    testing.assertEqual(
        parseTimestamp("2000-02-29T12:00:00.123456789Z", ""),
        [951825600, 123456789]);
    testing.assertEqual(
        parseTimestamp("9999-12-31T23:59:59.999999999Z", ""),
        [TIMESTAMP_MAX, 999999999]);
    for (def bad in [
        "1970-01-01 00:00:00Z",
        "1970-01-01T00:00:00z",
        "1970-01-01T00:00:00",
        "1970-02-30T00:00:00Z",
        "1900-02-29T00:00:00Z",
        "1970-01-01T24:00:00Z",
        "1970-01-01T00:00:60Z",
        "1970-01-01T00:00:00.Z",
        "1970-01-01T00:00:00.1234567890Z",
        "1970-01-01T00:00:00+0100",
        "0000-12-31T00:00:00Z",
        "0001-01-01T00:00:00+00:01",
        "+970-01-01T00:00:00Z"
    ]) {
        testing.assertThrowsArgs("parseTimestamp", [$bad, ""], ERROR_KIND);
    }
}

func testCivilDaysRoundTrip() {
    for (def d in [-719162, -1, 0, 1, 59, 60, 11016, 2932896]) {
        def ymd as list of int init civilFromDays($d);
        testing.assertEqual(daysFromCivil($ymd[0], $ymd[1], $ymd[2]), $d);
    }
    testing.assertEqual(civilFromDays(11016), [2000, 2, 29]);
    testing.assertEqual(civilFromDays(-719162), [1, 1, 1]);
}

func testDurationsFormatAndParse() {
    testing.assertEqual(durationText(1, 500000000, ""), "1.500s");
    testing.assertEqual(durationText(0, -1, ""), "-0.000000001s");
    testing.assertEqual(durationText(-3, 0, ""), "-3s");
    testing.assertEqual(durationText(0, 0, ""), "0s");
    testing.assertThrowsArgs("durationText", [1, -1, ""], ERROR_KIND);
    testing.assertThrowsArgs("durationText", [DURATION_MAX + 1, 0, ""], ERROR_KIND);
    testing.assertEqual(parseDuration("1.5s", ""), [1, 500000000]);
    testing.assertEqual(parseDuration("-0.000000001s", ""), [0, -1]);
    testing.assertEqual(parseDuration("315576000000s", ""), [DURATION_MAX, 0]);
    for (def bad in [
        "1",
        "1.s",
        ".5s",
        "1.5 s",
        "+1s",
        "1e3s",
        "315576000001s",
        "1.0000000001s",
        "--1s",
        "s"
    ]) {
        testing.assertThrowsArgs("parseDuration", [$bad, ""], ERROR_KIND);
    }
}

func testFieldMasksConvertTheirPaths() {
    testing.assertEqual(roundTrip3("test.v1.Known", '{"mask": ""}'), '{"mask":""}');
    testing.assertEqual(
        encode3("test.v1.Known", '{"mask": "a.bC,d"}'),
        wire.encode([
            wire.messageField(7, [wire.stringField(1, "a.b_c"), wire.stringField(1, "d")])
        ]));
    testing.assertThrowsArgs("encode3", ["test.v1.Known", '{"mask": "a_b"}'], ERROR_KIND);
    testing.assertThrowsArgs("encode3", ["test.v1.Known", '{"mask": "a,,b"}'], ERROR_KIND);
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Known", wireText([wire.messageField(7, [wire.stringField(1, "Bad")])])],
        ERROR_KIND);
}

func testValuesTakeAnyJson() {
    testing.assertEqual(roundTrip3("test.v1.Known", '{"anyValue": null}'), '{"anyValue":null}');
    testing.assertEqual(
        roundTrip3("test.v1.Known", '{"anyValue": {"a": [1, {"b": null}], "c": false}}'),
        '{"anyValue":{"a":[1.0,{"b":null}],"c":false}}');
    testing.assertEqual(
        roundTrip3("test.v1.Known", '{"anyValue": 12345678901234567890}'),
        '{"anyValue":12345678901234567000.0}');
    testing.assertEqual(
        roundTrip3("test.v1.Known", '{"meta": {}, "list": []}'),
        '{"meta":{},"list":[]}');
    testing.assertEqual(
        encode3("test.v1.Known", '{"anyValue": false}'),
        wire.encode([wire.messageField(4, [wire.boolField(4, false)])]));
}

func testValueRefusesAnEmptyOrNonFiniteValue() {
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Known", wireText([wire.messageField(4, [])])],
        ERROR_KIND);
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Known", wireText([wire.messageField(4, [wire.fixed64Field(2, DOUBLE_NAN)])])],
        ERROR_KIND);
    testing.assertThrowsArgs("encode3", ["test.v1.Known", '{"meta": []}'], ERROR_KIND);
    testing.assertThrowsArgs("encode3", ["test.v1.Known", '{"list": {}}'], ERROR_KIND);
}

func testNullValueFieldsAreNull() {
    testing.assertEqual(roundTrip3("test.v1.Known", '{"nullValue": null}'), '{}');
    testing.assertEqual(
        encode3("test.v1.Known", '{"nullValue": "NULL_VALUE"}'),
        encode3("test.v1.Known", '{"nullValue": null}'));
    def o as Options init options();
    $o.emitDefaults = true;
    $o.enumsAsInts = true;
    def v as json.Value init decode(schema3(), "test.v1.Known", binary.make(0), $o);
    testing.assertEqual(json.encode($v), '{"nullValue":null,"times":[]}');
}

func testWrappersAreTheirValues() {
    testing.assertEqual(
        encode3("test.v1.Known", '{"maybeInt": 0}'),
        wire.encode([wire.messageField(8, [])]));
    testing.assertEqual(encode3("test.v1.Known", '{"maybeInt": null}'), binary.make(0));
    testing.assertEqual(
        roundTrip3("test.v1.Known", '{"maybeBig": 7, "maybeText": "", "maybeFloat": "NaN"}'),
        '{"maybeText":"","maybeBig":"7","maybeFloat":"NaN"}');
    testing.assertThrowsArgs(
        "encode3",
        ["test.v1.Known", '{"maybeInt": {"value": 1}}'],
        ERROR_KIND);
}

func testAnyEmbedsTheNamedType() {
    testing.assertEqual(
        roundTrip3(
            "test.v1.Known",
            '{"payload": {"@type": "x/google.protobuf.Duration", "value": "2s"}}'),
        '{"payload":{"@type":"x/google.protobuf.Duration","value":"2s"}}');
    testing.assertEqual(
        roundTrip3(
            "test.v1.Known",
            '{"payload": {"@type": "type.googleapis.com/test.v1.Node", "kids": [{"name": "k"}]}}'),
        '{"payload":{"@type":"type.googleapis.com/test.v1.Node","kids":[{"name":"k"}]}}');
    testing.assertEqual(roundTrip3("test.v1.Known", '{"payload": {}}'), '{"payload":{}}');
    testing.assertEqual(
        roundTrip3("test.v1.Known", '{"payload": {"@type": "a/test.v1.Point"}}'),
        '{"payload":{"@type":"a/test.v1.Point"}}');
}

func testAnyRefusesWhatItCannotResolve() {
    for (def bad in [
        '{"payload": {"x": 1}}',
        '{"payload": {"@type": 5}}',
        '{"payload": {"@type": "test.v1.Point"}}',
        '{"payload": {"@type": "a/"}}',
        '{"payload": {"@type": "a/test.v1.Nope"}}',
        '{"payload": {"@type": "a/test.v1.Point", "z": 1}}',
        '{"payload": {"@type": "a/google.protobuf.Duration", "seconds": 1}}',
        '{"payload": {"@type": "a/google.protobuf.Duration"}}',
        '{"payload": []}'
    ]) {
        testing.assertThrowsArgs("encode3", ["test.v1.Known", $bad], ERROR_KIND);
    }
    testing.assertThrowsArgs(
        "decode3",
        ["test.v1.Known", wireText([wire.messageField(6, [wire.bytesField(2, bytesOf([8, 1]))])])],
        ERROR_KIND);
}

func testTimestampsAndDurationsRefuseOtherJson() {
    testing.assertThrowsArgs("encode3", ["test.v1.Known", '{"at": 0}'], ERROR_KIND);
    testing.assertThrowsArgs("encode3", ["test.v1.Known", '{"took": 1}'], ERROR_KIND);
    testing.assertThrowsArgs(
        "decode3",
        [
            "test.v1.Known",
            wireText([wire.messageField(1, [wire.varintField(1, TIMESTAMP_MAX + 1)])])
        ],
        ERROR_KIND);
    testing.assertThrowsArgs(
        "decode3",
        [
            "test.v1.Known",
            wireText([wire.messageField(2, [wire.varintField(1, 1), wire.varintField(2, -1)])])
        ],
        ERROR_KIND);
}

func testWellKnownTypesDecodeAtTheTop() {
    def s as Schema init schema3();
    testing.assertEqual(
        toJson($s, "google.protobuf.Timestamp", binary.make(0)),
        '"1970-01-01T00:00:00Z"');
    testing.assertEqual(
        toJson($s, "google.protobuf.Struct", fromJson($s, "google.protobuf.Struct", '{"a": "b"}')),
        '{"a":"b"}');
    testing.assertEqual(toJson($s, "google.protobuf.Int32Value", binary.make(0)), "0");
    testing.assertEqual(fromJson($s, "google.protobuf.Duration", '"0s"'), binary.make(0));
}
