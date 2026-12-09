# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# protobuf - white-box tests for the scalar conversions. Spliced into
# protobuf_test.j via include.

func testIsJsonNumberFollowsTheJsonGrammar() {
    for (def ok in ["0", "-0", "12", "-12", "1.5", "1e3", "1E+3", "2.5e-7"]) {
        testing.assertTrue(isJsonNumber($ok));
    }
    for (def bad in ["", "-", "01", "1.", ".5", "1e", "+1", "1 ", " 1", "0x10", "NaN", "1e+"]) {
        testing.assertFalse(isJsonNumber($bad));
    }
}

func testUnsignedTextReadsTheBitPattern() {
    testing.assertEqual(unsignedText(0), "0");
    testing.assertEqual(unsignedText(9223372036854775807), "9223372036854775807");
    testing.assertEqual(unsignedText(-9223372036854775807 - 1), "9223372036854775808");
    testing.assertEqual(unsignedText(-1), "18446744073709551615");
}

func testJsonIntegerTakesNumbersAndStrings() {
    testing.assertEqual(jsonInteger(json.decode("7"), "int32", ""), 7);
    testing.assertEqual(jsonInteger(json.decode("1e2"), "int32", ""), 100);
    testing.assertEqual(jsonInteger(json.decode("2.0"), "int32", ""), 2);
    testing.assertEqual(jsonInteger(json.decode('"-5"'), "sint64", ""), -5);
    testing.assertEqual(jsonInteger(json.decode('"1.5e1"'), "int64", ""), 15);
    testing.assertEqual(jsonInteger(json.decode('"18446744073709551615"'), "uint64", ""), -1);
    testing.assertEqual(jsonInteger(json.decode("18446744073709551615"), "fixed64", ""), -1);
    testing.assertEqual(
        jsonInteger(json.decode('"9223372036854775808"'), "uint64", ""),
        -9223372036854775807 - 1);
    testing.assertEqual(jsonInteger(json.decode("-2147483648"), "sfixed32", ""), -2147483648);
    testing.assertEqual(jsonInteger(json.decode("4294967295"), "fixed32", ""), 4294967295);
}

func integerOf(text as string, kind as string) as int {
    return jsonInteger(json.decode($text), $kind, "");
}

func testJsonIntegerRefusesWhatIsNotAnIntegerOfTheKind() {
    for (def c in [
        ["1.5", "int32"],
        ['"1.5"', "int64"],
        ["2147483648", "int32"],
        ["99999999999999999999", "sint64"],
        ["-1", "uint32"],
        ["4294967296", "fixed32"],
        ['"-1"', "uint64"],
        ['"18446744073709551616"', "uint64"],
        ['"9223372036854775808"', "int64"],
        ["true", "int32"],
        ["null", "int32"],
        ['"0x10"', "int32"],
        ['" 1"', "int32"],
        ['"NaN"', "int64"]
    ]) {
        testing.assertThrowsArgs("integerOf", $c, ERROR_KIND);
    }
}

func testDoubleJsonWritesNanAndTheInfinities() {
    testing.assertEqual(json.encode(doubleJson(DOUBLE_NAN)), '"NaN"');
    testing.assertEqual(json.encode(doubleJson(0x7FF0000000000001)), '"NaN"');
    testing.assertEqual(json.encode(doubleJson(DOUBLE_INF)), '"Infinity"');
    testing.assertEqual(json.encode(doubleJson(DOUBLE_NEG_INF)), '"-Infinity"');
    testing.assertEqual(json.encode(doubleJson(float64Bits(-2.5))), "-2.5");
}

func testFloatJsonWritesTheShortestFloat32() {
    testing.assertEqual(json.encode(floatJson(float32Bits(0.1))), "0.1");
    testing.assertEqual(json.encode(floatJson(float32Bits(1.1))), "1.1");
    testing.assertEqual(json.encode(floatJson(float32Bits(16777216.0))), "16777216.0");
    testing.assertEqual(json.encode(floatJson(float32Bits(1.0e-45))), "1e-45");
    testing.assertEqual(json.encode(floatJson(FLOAT_MAX_BITS)), "3.4028235e+38");
    testing.assertEqual(json.encode(floatJson(FLOAT_NAN)), '"NaN"');
    testing.assertEqual(json.encode(floatJson(FLOAT_INF)), '"Infinity"');
    testing.assertEqual(json.encode(floatJson(FLOAT_NEG_INF)), '"-Infinity"');
}

func testFloat32BitsRoundsJustAboveTheLargestFloat() {
    testing.assertEqual(float32Bits(3.4028235e38), FLOAT_MAX_BITS);
    testing.assertEqual(float32Bits(-3.4028235e38), FLOAT_MAX_BITS + 0x80000000);
    testing.assertEqual(float32Bits(3.5e38), -1);
    testing.assertEqual(float32Bits(1.0), 0x3F800000);
}

func floatBitsOf(text as string, kind as string) as int {
    return jsonFloatBits(json.decode($text), $kind, "");
}

func testJsonFloatBitsTakesNumbersStringsAndSpecials() {
    testing.assertEqual(floatBitsOf("1.5", "double"), float64Bits(1.5));
    testing.assertEqual(floatBitsOf("3", "double"), float64Bits(3.0));
    testing.assertEqual(floatBitsOf('"-0.25"', "double"), float64Bits(-0.25));
    testing.assertEqual(floatBitsOf('"NaN"', "double"), DOUBLE_NAN);
    testing.assertEqual(floatBitsOf('"-Infinity"', "float"), FLOAT_NEG_INF);
    testing.assertEqual(floatBitsOf("0.1", "float"), 0x3DCCCCCD);
    for (def c in [
        ['"nan"', "double"],
        ['"inf"', "float"],
        ["1e39", "float"],
        ['"1e400"', "double"],
        ["true", "double"],
        ['"1.5x"', "double"]
    ]) {
        testing.assertThrowsArgs("floatBitsOf", $c, ERROR_KIND);
    }
}

func testTextBytesTakesBothAlphabetsPaddedOrNot() {
    def want as bytes init bytesOf([251, 255, 191]);
    testing.assertEqual(textBytes("+/+/", ""), $want);
    testing.assertEqual(textBytes("-_-_", ""), $want);
    testing.assertEqual(textBytes("AQ", ""), bytesOf([1]));
    testing.assertEqual(textBytes("AQ==", ""), bytesOf([1]));
    testing.assertEqual(textBytes("AQI", ""), bytesOf([1, 2]));
    testing.assertEqual(len(textBytes("", "")), 0);
    testing.assertEqual(bytesText($want), "+/+/");
    for (def bad in ["A", "AQ=", "A Q=", "AR==", "#a=="]) {
        testing.assertThrowsArgs("textBytes", [$bad, ""], ERROR_KIND);
    }
}

func testCamelNameFollowsProtoc() {
    testing.assertEqual(camelName("f_double"), "fDouble");
    testing.assertEqual(camelName("by_id"), "byId");
    testing.assertEqual(camelName("plain"), "plain");
    testing.assertEqual(camelName("a__b_"), "aB");
    testing.assertEqual(camelName("x_1"), "x1");
}

func testFieldMaskPathsConvertBothWays() {
    testing.assertEqual(maskToJson("f_double"), "fDouble");
    testing.assertEqual(maskToJson("origin.label_text"), "origin.labelText");
    testing.assertEqual(maskToJson("Upper"), "");
    testing.assertEqual(maskToJson("a__b"), "");
    testing.assertEqual(maskToJson("a_1"), "");
    testing.assertEqual(maskToJson("trailing_"), "");
    testing.assertEqual(maskFromJson("origin.labelText"), "origin.label_text");
    testing.assertEqual(maskFromJson("a_b"), "");
}

func depthOf(n as int) as int {
    return depthLimit(Options{
        emitDefaults: false,
        enumsAsInts: false,
        protoNames: false,
        maxDepth: $n
    });
}

func testDepthLimitTakesZeroAsTheDefault() {
    def top as int init MAX_DEPTH;
    if (meta.BUILD == "tinygo") {
        $top = MAX_DEPTH_TINY;
    }
    testing.assertEqual(depthOf(0), $top);
    testing.assertEqual(depthOf(5), 5);
    testing.assertThrowsArgs("depthOf", [-1], ERROR_KIND);
    testing.assertThrowsArgs("depthOf", [$top + 1], ERROR_KIND);
}

func testPointerEscapesTildeAndSlash() {
    testing.assertEqual(pointer("a/b~c"), "/a~1b~0c");
    testing.assertEqual(pointer(""), "/");
}
