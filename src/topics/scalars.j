# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# protobuf - scalar conversions between wire values and ProtoJSON: 64-bit
# integers as decimal strings, unsigned 64-bit values held as their bit
# pattern, floats with NaN and the infinities, bytes as base64, names in
# lowerCamelCase. Spliced into protobuf.j via include.

# 2^64, the offset between a uint64 above MAX_INT and its int bit pattern.
def const POW64 as string init "18446744073709551616";

# The bit patterns protobuf writes for NaN and the infinities.
def const DOUBLE_NAN as int init 0x7FF8000000000000;
def const DOUBLE_INF as int init 0x7FF0000000000000;
def const DOUBLE_NEG_INF as int init -4503599627370496;
def const FLOAT_NAN as int init 0x7FC00000;
def const FLOAT_INF as int init 0x7F800000;
def const FLOAT_NEG_INF as int init 0xFF800000;

# The largest float32, and the bound below which a larger value rounds to it
# (the largest float32 plus half its last-place unit, 2^103).
def const FLOAT_MAX_BITS as int init 0x7F7FFFFF;
def const FLOAT_ROUNDS_TO_MAX as float init 3.4028235677973366e38;

# The scalar types by the wire type they use.
def const VARINT_KINDS as list of string init [
    "int32",
    "int64",
    "uint32",
    "uint64",
    "sint32",
    "sint64",
    "bool",
    "enum"
];
def const FIXED64_KINDS as list of string init ["fixed64", "sfixed64", "double"];
def const FIXED32_KINDS as list of string init ["fixed32", "sfixed32", "float"];

# protobuf's type numbers (FieldDescriptorProto.Type), index = number.
def const TYPE_NAMES as list of string init [
    "",
    "double",
    "float",
    "int64",
    "uint64",
    "int32",
    "fixed64",
    "fixed32",
    "bool",
    "string",
    "group",
    "message",
    "bytes",
    "uint32",
    "enum",
    "sfixed32",
    "sfixed64",
    "sint32",
    "sint64"
];

/**
 * Throw a SchemaError.
 *
 * @param message {string} the text after `protobuf: `
 * @param path {string} where, or ""
 * @return {null} never returns
 */
func fail(message as string, path as string) as null {
    throw SchemaError{kind: ERROR_KIND, message: "protobuf: " + $message, path: $path};
}

/**
 * The wire type a scalar kind is written with.
 *
 * @param kind {string} a field kind
 * @return {string} `"varint"`, `"fixed64"`, `"fixed32"` or `"bytes"`
 */
func wireOf(kind as string) as string {
    if (lists.contains(VARINT_KINDS, $kind)) {
        return "varint";
    }
    if (lists.contains(FIXED64_KINDS, $kind)) {
        return "fixed64";
    }
    if (lists.contains(FIXED32_KINDS, $kind)) {
        return "fixed32";
    }
    return "bytes";
}

/**
 * Whether a repeated field of this kind can be packed.
 *
 * @param kind {string} a field kind
 * @return {bool} true for the numeric kinds, bool and enum
 */
func packable(kind as string) as bool {
    return wireOf($kind) != "bytes";
}

/**
 * Whether a kind's ProtoJSON form is a decimal string (the 64-bit integers).
 *
 * @param kind {string} a field kind
 * @return {bool} true for int64, uint64, sint64, fixed64 and sfixed64
 */
func isLong(kind as string) as bool {
    return lists.contains(["int64", "uint64", "sint64", "fixed64", "sfixed64"], $kind);
}

/**
 * Wrap an int as a json.Value.
 *
 * @param n {int} the number
 * @return {json.Value} a JSON number
 */
func jsonInt(n as int) as json.Value {
    return json.get(json.list([$n]), "/0");
}

/**
 * Wrap a string as a json.Value.
 *
 * @param s {string} the text
 * @return {json.Value} a JSON string
 */
func jsonString(s as string) as json.Value {
    return json.get(json.list([$s]), "/0");
}

/**
 * Wrap a bool as a json.Value.
 *
 * @param b {bool} the flag
 * @return {json.Value} JSON true or false
 */
func jsonBool(b as bool) as json.Value {
    return json.get(json.list([$b]), "/0");
}

/**
 * Wrap a float as a json.Value.
 *
 * @param x {float} the number
 * @return {json.Value} a JSON number
 */
func jsonFloat(x as float) as json.Value {
    return json.get(json.list([$x]), "/0");
}

/**
 * JSON null as a json.Value.
 *
 * @return {json.Value} JSON null
 */
func jsonNull() as json.Value {
    return json.decode("null");
}

/**
 * A uint64 held as its int bit pattern, in decimal.
 *
 * @param bits {int} the 64 bits; negative for 2^63 and above
 * @return {string} the unsigned value
 */
func unsignedText(bits as int) as string {
    if ($bits >= 0) {
        return convert.toString($bits);
    }
    return convert.toString(decimal.add($bits, POW64));
}

/**
 * Whether a string is a JSON number (`-`, digits without a leading zero, an
 * optional fraction and exponent).
 *
 * @param s {string} the text
 * @return {bool} true when the whole text is one JSON number
 */
func isJsonNumber(s as string) as bool {
    def cs as list of string init strings.chars($s);
    def n as int init len($cs);
    def i as int init 0;
    if ($i < $n and $cs[$i] == "-") {
        $i = $i + 1;
    }
    if ($i >= $n or not isDigit($cs[$i])) {
        return false;
    }
    if ($cs[$i] == "0") {
        $i = $i + 1;
    } else {
        while ($i < $n and isDigit($cs[$i])) {
            $i = $i + 1;
        }
    }
    if ($i < $n and $cs[$i] == ".") {
        $i = $i + 1;
        if ($i >= $n or not isDigit($cs[$i])) {
            return false;
        }
        while ($i < $n and isDigit($cs[$i])) {
            $i = $i + 1;
        }
    }
    if ($i < $n and ($cs[$i] == "e" or $cs[$i] == "E")) {
        $i = $i + 1;
        if ($i < $n and ($cs[$i] == "+" or $cs[$i] == "-")) {
            $i = $i + 1;
        }
        if ($i >= $n or not isDigit($cs[$i])) {
            return false;
        }
        while ($i < $n and isDigit($cs[$i])) {
            $i = $i + 1;
        }
    }
    return $i == $n;
}

/**
 * Whether a one-character string is an ASCII digit.
 *
 * @param c {string} one character
 * @return {bool} true for 0 to 9
 */
func isDigit(c as string) as bool {
    return $c >= "0" and $c <= "9";
}

/**
 * The inclusive range of an integer kind, as decimal strings.
 *
 * @param kind {string} an integer field kind (or enum)
 * @return {list of string} `[low, high]`
 */
func integerRange(kind as string) as list of string {
    match ($kind) {
        when "int32", "sint32", "sfixed32", "enum" { return ["-2147483648", "2147483647"]; }
        when "uint32", "fixed32" { return ["0", "4294967295"]; }
        when "uint64", "fixed64" { return ["0", "18446744073709551615"]; }
    }
    return ["-9223372036854775808", "9223372036854775807"];
}

/**
 * Read a ProtoJSON integer: a JSON number with an integral value, or a
 * string holding one.
 *
 * @param v {json.Value} the value
 * @param kind {string} the field kind, for the range
 * @param path {string} where, for errors
 * @return {int} the value; a uint64 or fixed64 above MAX_INT as its bit pattern
 */
func jsonInteger(v as json.Value, kind as string, path as string) as int {
    def t as string init json.typeOf($v);
    if ($t == "int" and $kind != "uint64" and $kind != "fixed64") {
        def n as int;
        try {
            $n = json.asInt($v);
        } catch (e) {
            if ($e.kind != "json") {
                throw $e;
            }
            fail("{$kind} expects an integer in its range", $path);
        }
        return smallInteger($n, $kind, $path);
    }
    def d as decimal.Decimal;
    if ($t == "int" or $t == "float") {
        $d = json.asDecimal($v);
    } elseif ($t == "string") {
        def s as string init json.asString($v);
        if (not isJsonNumber($s)) {
            fail("{$kind} expects an integer, got the string \"{$s}\"", $path);
        }
        $d = decimal.from($s);
    } else {
        fail("{$kind} expects an integer, got {$t}", $path);
    }
    if (not decimal.isInteger($d)) {
        fail("{$kind} expects an integer, got {$d}", $path);
    }
    def r as list of string init integerRange($kind);
    if (decimal.compare($d, $r[0]) < 0 or decimal.compare($d, $r[1]) > 0) {
        fail("{$d} is outside the {$kind} range", $path);
    }
    if (decimal.compare($d, "9223372036854775807") > 0) {
        return decimal.toInt(decimal.sub($d, POW64));
    }
    return decimal.toInt($d);
}

/**
 * Check an int against the range of a signed or 32-bit integer kind (not
 * uint64 or fixed64, whose range passes MAX_INT).
 *
 * @param n {int} the value
 * @param kind {string} the field kind (or enum)
 * @param path {string} where, for errors
 * @return {int} the value
 */
func smallInteger(n as int, kind as string, path as string) as int {
    match ($kind) {
        when "int32", "sint32", "sfixed32", "enum" {
            if ($n < -2147483648 or $n > 2147483647) {
                fail("{$n} is outside the {$kind} range", $path);
            }
        }
        when "uint32", "fixed32" {
            if ($n < 0 or $n > 4294967295) {
                fail("{$n} is outside the {$kind} range", $path);
            }
        }
    }
    return $n;
}

/**
 * An integer as decimal text.
 *
 * @param n {int} the integer
 * @return {string} its digits
 */
func intText(n as int) as string {
    return convert.toString($n);
}

/**
 * ProtoJSON's text for a float or double that is no number.
 *
 * @param kind {string} `"float"` (32 bits) or `"double"` (64 bits)
 * @param bits {int} the IEEE 754 pattern
 * @return {string} "NaN", "Infinity" or "-Infinity"; "" for a finite value
 */
func specialFloat(kind as string, bits as int) as string {
    def exponent as bool init (($bits >> 52) & 0x7FF) == 0x7FF;
    def fraction as int init $bits & 0xFFFFFFFFFFFFF;
    def negative as bool init $bits < 0;
    if ($kind == "float") {
        $exponent = (($bits >> 23) & 0xFF) == 0xFF;
        $fraction = $bits & 0x7FFFFF;
        $negative = ($bits >> 31) == 1;
    }
    if (not $exponent) {
        return "";
    }
    if ($fraction != 0) {
        return "NaN";
    }
    if ($negative) {
        return "-Infinity";
    }
    return "Infinity";
}

/**
 * A finite float or double from its bits. A float is the shortest decimal
 * that reads back as the same float32 (`0.1`, not `0.10000000149011612`).
 *
 * @param kind {string} `"float"` (32 bits) or `"double"` (64 bits)
 * @param bits {int} the IEEE 754 pattern
 * @return {float} the number
 */
func finiteFloat(kind as string, bits as int) as float {
    if ($kind == "double") {
        return binary.readFloat("le", binary.fromInt("le", $bits, 8), 0, 8);
    }
    def x as float init binary.readFloat("le", binary.fromUint("le", $bits, 4), 0, 4);
    for (def digits in 0..9) {
        def y as float init convert.toFloat(io.sprintf(
            "%f|sci=true|prec=" + convert.toString($digits),
            $x));
        if (float32Bits($y) == $bits) {
            return $y;
        }
    }
    return $x;
}

/**
 * The ProtoJSON value of a double from its 64 bits.
 *
 * @param bits {int} the IEEE 754 binary64 pattern
 * @return {json.Value} a number, or "NaN", "Infinity", "-Infinity"
 */
func doubleJson(bits as int) as json.Value {
    def special as string init specialFloat("double", $bits);
    if ($special != "") {
        return jsonString($special);
    }
    return jsonFloat(finiteFloat("double", $bits));
}

/**
 * The ProtoJSON value of a float from its 32 bits.
 *
 * @param bits {int} the IEEE 754 binary32 pattern, 0 to 2^32 - 1
 * @return {json.Value} a number, or "NaN", "Infinity", "-Infinity"
 */
func floatJson(bits as int) as json.Value {
    def special as string init specialFloat("float", $bits);
    if ($special != "") {
        return jsonString($special);
    }
    return jsonFloat(finiteFloat("float", $bits));
}

/**
 * The binary32 bits a float rounds to; -1 when it is beyond float32's range.
 * A value above the largest float32 by less than half a unit in the last
 * place rounds down to it, as IEEE 754 rounding does (`3.4028235e38`).
 *
 * @param x {float} the number
 * @return {int} the 32 bits, or -1
 */
func float32Bits(x as float) as int {
    try {
        return binary.readUint("le", binary.fromFloat("le", $x, 4), 0, 4);
    } catch (e) {
        if ($e.kind != "runtime") {
            throw $e;
        }
    }
    if ($x > 0.0 and $x < FLOAT_ROUNDS_TO_MAX) {
        return FLOAT_MAX_BITS;
    }
    if ($x < 0.0 and -$x < FLOAT_ROUNDS_TO_MAX) {
        return FLOAT_MAX_BITS + 0x80000000;
    }
    return -1;
}

/**
 * The binary64 bits of a float.
 *
 * @param x {float} the number
 * @return {int} the 64 bits
 */
func float64Bits(x as float) as int {
    return binary.readInt("le", binary.fromFloat("le", $x, 8), 0, 8);
}

/**
 * Read a ProtoJSON double or float: a JSON number, a string holding one, or
 * "NaN", "Infinity", "-Infinity".
 *
 * @param v {json.Value} the value
 * @param kind {string} `"double"` or `"float"`
 * @param path {string} where, for errors
 * @return {int} the bits to write: 64 for a double, 32 for a float
 */
func jsonFloatBits(v as json.Value, kind as string, path as string) as int {
    def t as string init json.typeOf($v);
    def s as string;
    if ($t == "int" or $t == "float") {
        $s = json.encode($v);
    } elseif ($t == "string") {
        $s = json.asString($v);
        match ($s) {
            when "NaN" { if ($kind == "float") {
                return FLOAT_NAN;
            }
            return DOUBLE_NAN; }
            when "Infinity" { if ($kind == "float") {
                return FLOAT_INF;
            }
            return DOUBLE_INF; }
            when "-Infinity" {
                if ($kind == "float") {
                    return FLOAT_NEG_INF;
                }
                return DOUBLE_NEG_INF;
            }
        }
        if (not isJsonNumber($s)) {
            fail("{$kind} expects a number, got the string \"{$s}\"", $path);
        }
    } else {
        fail("{$kind} expects a number, got {$t}", $path);
    }
    def x as float;
    try {
        $x = decimal.toFloat(decimal.from($s));
    } catch (e) {
        if ($e.kind == "limit") {
            throw $e;
        }
        fail("{$s} is outside the {$kind} range", $path);
    }
    if ($x == 0.0 and strings.startsWith($s, "-")) {
        $x = -0.0;
    }
    if ($kind == "float") {
        def b as int init float32Bits($x);
        if ($b < 0) {
            fail("{$s} is outside the float range", $path);
        }
        return $b;
    }
    return float64Bits($x);
}

/**
 * Bytes as ProtoJSON writes them: standard base64 with padding.
 *
 * @param b {bytes} the data
 * @return {string} base64
 */
func bytesText(b as bytes) as string {
    return encoding.toText("base64", $b);
}

/**
 * Read ProtoJSON bytes: standard or URL-safe base64, padded or not.
 *
 * @param s {string} the text
 * @param path {string} where, for errors
 * @return {bytes} the data
 */
func textBytes(s as string, path as string) as bytes {
    def t as string init strings.replace(strings.replace($s, "-", "+"), "_", "/");
    if (not strings.contains($t, "=")) {
        match (len($t) % 4) {
            when 1 { fail("bytes expects base64, got \"{$s}\"", $path); }
            when 2 { $t = $t + "=="; }
            when 3 { $t = $t + "="; }
        }
    }
    try {
        return encoding.fromText("base64", $t);
    } catch (e) {
        if ($e.kind != "encoding") {
            throw $e;
        }
    }
    fail("bytes expects base64, got \"{$s}\"", $path);
    return encoding.fromText("base64", "");
}

/**
 * A field name in lowerCamelCase, as protoc derives a JSON name: each `_` is
 * dropped and the character after it upper-cased.
 *
 * @param name {string} the field name
 * @return {string} the JSON name
 */
func camelName(name as string) as string {
    def out as list of string;
    def up as bool init false;
    for (def c in strings.chars($name)) {
        if ($c == "_") {
            $up = true;
        } elseif ($up) {
            $out[] = strings.upper($c);
            $up = false;
        } else {
            $out[] = $c;
        }
    }
    return strings.join($out, "");
}

/**
 * A FieldMask path in its JSON form: `_` plus a lower-case letter becomes the
 * upper-case letter. The empty string when the path has no JSON form (an
 * upper-case letter, or `_` not followed by a lower-case letter).
 *
 * @param path {string} a snake_case path, dots between fields
 * @return {string} the lowerCamelCase path, or ""
 */
func maskToJson(path as string) as string {
    def out as list of string;
    def up as bool init false;
    for (def c in strings.chars($path)) {
        if ($c >= "A" and $c <= "Z") {
            return "";
        }
        if ($up) {
            if ($c < "a" or $c > "z") {
                return "";
            }
            $out[] = strings.upper($c);
            $up = false;
        } elseif ($c == "_") {
            $up = true;
        } else {
            $out[] = $c;
        }
    }
    if ($up) {
        return "";
    }
    return strings.join($out, "");
}

/**
 * A FieldMask path from its JSON form: each upper-case letter becomes `_`
 * and the lower-case letter. The empty string when the text holds a `_`.
 *
 * @param text {string} a lowerCamelCase path
 * @return {string} the snake_case path, or ""
 */
func maskFromJson(text as string) as string {
    def out as list of string;
    for (def c in strings.chars($text)) {
        if ($c == "_") {
            return "";
        }
        if ($c >= "A" and $c <= "Z") {
            $out[] = "_" + strings.lower($c);
        } else {
            $out[] = $c;
        }
    }
    return strings.join($out, "");
}

/**
 * The nesting limit for one call.
 *
 * @param o {Options} the caller's options
 * @return {int} the limit
 */
func depthLimit(o as Options) as int {
    def top as int init MAX_DEPTH;
    if (meta.BUILD == "tinygo") {
        $top = MAX_DEPTH_TINY;
    }
    if ($o.maxDepth < 0 or $o.maxDepth > $top) {
        fail("maxDepth must be 0 to {$top}, got {$o.maxDepth}", "");
    }
    if ($o.maxDepth == 0) {
        return $top;
    }
    return $o.maxDepth;
}

/**
 * The element limit for one decode.
 *
 * @param o {Options} the caller's options
 * @return {int} the limit
 */
func elementLimit(o as Options) as int {
    if ($o.maxElements < 0) {
        fail("maxElements must be 0 or more, got {$o.maxElements}", "");
    }
    if ($o.maxElements == 0) {
        return MAX_ELEMENTS;
    }
    return $o.maxElements;
}

/**
 * Throw "limit" past the nesting limit.
 *
 * @param depth {int} the nesting of the message about to be read or written
 * @param limit {int} the limit
 * @param path {string} where
 * @return {null} nothing
 */
func checkDepth(depth as int, limit as int, path as string) as null {
    if ($depth > $limit) {
        throw Error{
            kind: "limit",
            message: "protobuf: messages nest deeper than {$limit} at {$path}"
        };
    }
}

/**
 * A JSON Pointer token for a key.
 *
 * @param key {string} an object key
 * @return {string} `/` and the key with `~` and `/` escaped
 */
func pointer(key as string) as string {
    return "/" + strings.replace(strings.replace($key, "~", "~0"), "/", "~1");
}
