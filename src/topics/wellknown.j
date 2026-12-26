# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# protobuf - the well-known types with a special ProtoJSON form: Timestamp,
# Duration, FieldMask, Struct, Value, ListValue, Any and the nine wrappers.
# Empty is an ordinary message. Spliced into protobuf.j via include.

# The wrapper types, whose JSON form is their `value` field's.
def const WRAPPERS as list of string init [
    "google.protobuf.DoubleValue",
    "google.protobuf.FloatValue",
    "google.protobuf.Int64Value",
    "google.protobuf.UInt64Value",
    "google.protobuf.Int32Value",
    "google.protobuf.UInt32Value",
    "google.protobuf.BoolValue",
    "google.protobuf.StringValue",
    "google.protobuf.BytesValue"
];

# The other types with a special form.
def const SPECIAL as list of string init [
    "google.protobuf.Timestamp",
    "google.protobuf.Duration",
    "google.protobuf.FieldMask",
    "google.protobuf.Struct",
    "google.protobuf.Value",
    "google.protobuf.ListValue",
    "google.protobuf.Any"
];

# Timestamp's range: 0001-01-01T00:00:00Z to 9999-12-31T23:59:59.999999999Z.
def const TIMESTAMP_MIN as int init -62135596800;
def const TIMESTAMP_MAX as int init 253402300799;

# Duration's range: about +-10,000 years.
def const DURATION_MAX as int init 315576000000;

/**
 * Whether a message type has a special ProtoJSON form.
 *
 * @param name {string} the full type name
 * @return {bool} true for the well-known types above
 */
func isWellKnown(name as string) as bool {
    return lists.contains(WRAPPERS, $name) or lists.contains(SPECIAL, $name);
}

/**
 * Options for the inner, plain decode of a well-known type: defaults written
 * (so every field can be read back), JSON names.
 *
 * @param o {Options} the caller's options
 * @return {Options} the inner options
 */
func innerOptions(o as Options) as Options {
    def inner as Options init $o;
    $inner.emitDefaults = true;
    $inner.protoNames = false;
    return $inner;
}

/**
 * The last value of an integer field of a well-known type, 0 when absent.
 *
 * @param md {MessageDesc} the type
 * @param fields {list of wire.Field} its decoded fields
 * @param n {int} the field number
 * @param path {string} where
 * @return {int} the value
 */
func wellKnownInt(
    md as MessageDesc,
    fields as list of wire.Field,
    n as int,
    path as string) as int {
    def fd as FieldDesc init $md.fields[$md.byNumber[$n]];
    def v as int init 0;
    for (def f in $fields) {
        if ($f.number == $n) {
            checkWire($fd, $f, false, $path);
            $v = rawInts($fd.kind, $f)[0];
        }
    }
    return $v;
}

/**
 * Decode a well-known type into its special form.
 *
 * @param s {Schema} the schema
 * @param md {MessageDesc} the type
 * @param data {bytes} the encoded message
 * @param o {Options} the options
 * @param depth {int} its nesting
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {json.Value} the special form
 */
func decodeWellKnown(
    s as Schema,
    md as MessageDesc,
    data as bytes,
    o as Options,
    depth as int,
    limit as int,
    path as string) as json.Value {
    if (lists.contains(WRAPPERS, $md.name)) {
        return json.get(
            decodePlain($s, $md, $data, innerOptions($o), $depth, $limit, $path),
            "/value");
    }
    match ($md.name) {
        when "google.protobuf.Timestamp" {
            def fields as list of wire.Field init wire.decode($data);
            return jsonString(timestampText(
                wellKnownInt($md, $fields, 1, $path),
                wellKnownInt($md, $fields, 2, $path),
                $path));
        }
        when "google.protobuf.Duration" {
            def fields as list of wire.Field init wire.decode($data);
            return jsonString(durationText(
                wellKnownInt($md, $fields, 1, $path),
                wellKnownInt($md, $fields, 2, $path),
                $path));
        }
        when "google.protobuf.FieldMask" {
            def paths as list of string init json.asStrings(
                decodePlain($s, $md, $data, innerOptions($o), $depth, $limit, $path),
                "/paths");
            def out as list of string;
            for (def p in $paths) {
                def text as string init maskToJson($p);
                if ($text == "") {
                    fail("FieldMask path \"{$p}\" has no JSON form", $path);
                }
                $out[] = $text;
            }
            return jsonString(strings.join($out, ","));
        }
        when "google.protobuf.Struct" {
            return json.get(
                decodePlain($s, $md, $data, innerOptions($o), $depth, $limit, $path),
                "/fields");
        }
        when "google.protobuf.ListValue" {
            return json.get(
                decodePlain($s, $md, $data, innerOptions($o), $depth, $limit, $path),
                "/values");
        }
        when "google.protobuf.Value" {
            def inner as Options init $o;
            $inner.emitDefaults = false;
            $inner.protoNames = false;
            def v as json.Value init decodePlain($s, $md, $data, $inner, $depth, $limit, $path);
            def keys as list of string init json.keys($v);
            if (len($keys) == 0) {
                fail("Value has none of its kinds set", $path);
            }
            def x as json.Value init json.get($v, pointer($keys[0]));
            if ($keys[0] == "numberValue" and json.typeOf($x) == "string") {
                def text as string init json.asString($x);
                fail("Value.number_value is {$text}, which JSON cannot hold", $path);
            }
            return $x;
        }
    }
    return decodeAny($s, $md, $data, $o, $depth, $limit, $path);
}

/**
 * Decode a google.protobuf.Any: `{"@type": url, ...fields}`, or
 * `{"@type": url, "value": ...}` around a well-known type.
 *
 * @param s {Schema} the schema
 * @param md {MessageDesc} the Any type
 * @param data {bytes} the encoded Any
 * @param o {Options} the options
 * @param depth {int} its nesting
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {json.Value} the object
 */
func decodeAny(
    s as Schema,
    md as MessageDesc,
    data as bytes,
    o as Options,
    depth as int,
    limit as int,
    path as string) as json.Value {
    def url as string;
    def parts as list of bytes;
    def urlFd as FieldDesc init $md.fields[$md.byNumber[1]];
    def valueFd as FieldDesc init $md.fields[$md.byNumber[2]];
    for (def f in wire.decode($data)) {
        if ($f.number == 1) {
            checkWire($urlFd, $f, false, $path);
            $url = wire.asString($f);
        } elseif ($f.number == 2) {
            checkWire($valueFd, $f, false, $path);
            $parts = [$f.data];
        }
    }
    def value as bytes init binary.join($parts);
    if ($url == "") {
        if (len($value) > 0) {
            fail("Any has a value but no type_url", $path);
        }
        return json.map();
    }
    def inner as MessageDesc init anyType($s, $url, $path);
    def v as json.Value init decodeMessage(
        $s,
        $inner,
        $value,
        $o,
        $depth + 1,
        $limit,
        $path + "(" + $inner.name + ")");
    def out as json.Value init json.set(json.map(), "/@type", $url);
    if (isWellKnown($inner.name)) {
        return json.set($out, "/value", $v);
    }
    for (def k in json.keys($v)) {
        $out = json.set($out, pointer($k), json.get($v, pointer($k)));
    }
    return $out;
}

/**
 * The message type an Any's type URL names: the part after the last `/`.
 *
 * @param s {Schema} the schema
 * @param url {string} the type URL (`type.googleapis.com/test.v1.Point`)
 * @param path {string} where
 * @return {MessageDesc} the type
 */
func anyType(s as Schema, url as string, path as string) as MessageDesc {
    def slash as int init strings.lastIndexOf($url, "/");
    if ($slash < 0 or $slash == len($url) - 1) {
        fail("Any type URL \"{$url}\" has no type name after a /", $path);
    }
    def name as string init $url[$slash + 1..];
    if (not maps.has($s.messages, $name)) {
        fail("Any names type \"{$name}\", which is not in the schema", $path);
    }
    return $s.messages[$name];
}

/**
 * The days since 1970-01-01 of a civil date (proleptic Gregorian).
 *
 * @param y {int} the year
 * @param m {int} the month, 1 to 12
 * @param d {int} the day, 1 to 31
 * @return {int} the day number
 */
func daysFromCivil(y as int, m as int, d as int) as int {
    def yy as int init $y;
    if ($m <= 2) {
        $yy = $yy - 1;
    }
    def era as int init $yy // 400;
    def yoe as int init $yy - $era * 400;
    def mp as int init ($m + 9) % 12;
    def doy as int init (153 * $mp + 2) // 5 + $d - 1;
    def doe as int init $yoe * 365 + $yoe // 4 - $yoe // 100 + $doy;
    return $era * 146097 + $doe - 719468;
}

/**
 * The civil date of a day number since 1970-01-01.
 *
 * @param days {int} the day number
 * @return {list of int} `[year, month, day]`
 */
func civilFromDays(days as int) as list of int {
    def z as int init $days + 719468;
    def era as int init $z // 146097;
    def doe as int init $z - $era * 146097;
    def yoe as int init ($doe - $doe // 1460 + $doe // 36524 - $doe // 146096) // 365;
    def doy as int init $doe - (365 * $yoe + $yoe // 4 - $yoe // 100);
    def mp as int init (5 * $doy + 2) // 153;
    def d as int init $doy - (153 * $mp + 2) // 5 + 1;
    def m as int init $mp + 3;
    if ($mp >= 10) {
        $m = $mp - 9;
    }
    def y as int init $yoe + $era * 400;
    if ($m <= 2) {
        $y = $y + 1;
    }
    return [$y, $m, $d];
}

/**
 * A number with leading zeros.
 *
 * @param n {int} a non-negative number
 * @param width {int} the digits to fill
 * @return {string} the padded decimal
 */
func padded(n as int, width as int) as string {
    return io.sprintf("%d|pad=" + convert.toString($width) + "|fill=0", $n);
}

/**
 * Nanoseconds as a fraction: none, or 3, 6 or 9 digits after a dot.
 *
 * @param nanos {int} 0 to 999,999,999
 * @return {string} `""`, `.123`, `.123456` or `.123456789`
 */
func fractionText(nanos as int) as string {
    if ($nanos == 0) {
        return "";
    }
    if ($nanos % 1000000 == 0) {
        return io.sprintf(".%d|pad=3|fill=0", $nanos // 1000000);
    }
    if ($nanos % 1000 == 0) {
        return io.sprintf(".%d|pad=6|fill=0", $nanos // 1000);
    }
    return io.sprintf(".%d|pad=9|fill=0", $nanos);
}

/**
 * A Timestamp in RFC 3339 form, UTC.
 *
 * @param seconds {int} seconds since the Unix epoch
 * @param nanos {int} 0 to 999,999,999
 * @param path {string} where
 * @return {string} `1972-01-01T10:00:20.021Z`
 */
func timestampText(seconds as int, nanos as int, path as string) as string {
    if ($seconds < TIMESTAMP_MIN or $seconds > TIMESTAMP_MAX) {
        fail("Timestamp seconds {$seconds} is outside 0001-01-01 to 9999-12-31", $path);
    }
    if ($nanos < 0 or $nanos > 999999999) {
        fail("Timestamp nanos {$nanos} is outside 0 to 999999999", $path);
    }
    def ymd as list of int init civilFromDays($seconds // 86400);
    def rest as int init $seconds % 86400;
    return padded($ymd[0], 4) + "-" + padded($ymd[1], 2) + "-" + padded($ymd[2], 2) + "T" +
        padded($rest // 3600, 2) + ":" + padded($rest % 3600 // 60, 2) + ":" +
        padded($rest % 60, 2) + fractionText($nanos) + "Z";
}

/**
 * A Duration in ProtoJSON form.
 *
 * @param seconds {int} whole seconds
 * @param nanos {int} the fraction, with the sign of seconds
 * @param path {string} where
 * @return {string} `1.5s`, `-0.000000001s`
 */
func durationText(seconds as int, nanos as int, path as string) as string {
    if ($seconds < -DURATION_MAX or $seconds > DURATION_MAX) {
        fail("Duration seconds {$seconds} is outside +-{DURATION_MAX}", $path);
    }
    if ($nanos < -999999999 or $nanos > 999999999) {
        fail("Duration nanos {$nanos} is outside +-999999999", $path);
    }
    if (($seconds > 0 and $nanos < 0) or ($seconds < 0 and $nanos > 0)) {
        fail("Duration seconds and nanos have different signs", $path);
    }
    def sign as string;
    if ($seconds < 0 or $nanos < 0) {
        $sign = "-";
    }
    return $sign + convert.toString(math.abs($seconds)) + fractionText(math.abs($nanos)) + "s";
}

/**
 * The digits of a string, or -1 if any character is not a digit.
 *
 * @param s {string} the text
 * @return {int} the value, or -1
 */
func digitsValue(s as string) as int {
    if ($s == "") {
        return -1;
    }
    def n as int init 0;
    for (def c in strings.chars($s)) {
        if (not isDigit($c)) {
            return -1;
        }
        $n = $n * 10 + convert.toInt($c);
    }
    return $n;
}

/**
 * Nanoseconds from 1 to 9 fraction digits.
 *
 * @param digits {string} the digits after the dot
 * @return {int} the nanoseconds, or -1 if malformed
 */
func fractionNanos(digits as string) as int {
    if (len($digits) < 1 or len($digits) > 9) {
        return -1;
    }
    def n as int init digitsValue($digits);
    if ($n < 0) {
        return -1;
    }
    for (def i in len($digits)..9) {
        $n = $n * 10;
    }
    return $n;
}

/**
 * Whether a year, month and day name a real date.
 *
 * @param y {int} the year
 * @param m {int} the month
 * @param d {int} the day
 * @return {bool} true if the date exists
 */
func validDate(y as int, m as int, d as int) as bool {
    if ($m < 1 or $m > 12 or $d < 1) {
        return false;
    }
    def days as list of int init [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    def most as int init $days[$m - 1];
    if ($m == 2 and $y % 4 == 0 and ($y % 100 != 0 or $y % 400 == 0)) {
        $most = 29;
    }
    return $d <= $most;
}

/**
 * Parse a Timestamp from RFC 3339 (`Z` or an offset, 0 to 9 fraction digits).
 *
 * @param text {string} the timestamp
 * @param path {string} where
 * @return {list of int} `[seconds, nanos]`
 */
func parseTimestamp(text as string, path as string) as list of int {
    def bad as string init "Timestamp expects RFC 3339 like 1972-01-01T10:00:20.021Z, got " +
        "\"{$text}\"";
    if (len($text) < 20 or $text[4..5] != "-" or $text[7..8] != "-" or $text[10..11] != "T" or
        $text[13..14] != ":" or $text[16..17] != ":") {
        fail($bad, $path);
    }
    def y as int init digitsValue($text[0..4]);
    def mo as int init digitsValue($text[5..7]);
    def d as int init digitsValue($text[8..10]);
    def h as int init digitsValue($text[11..13]);
    def mi as int init digitsValue($text[14..16]);
    def sec as int init digitsValue($text[17..19]);
    if ($y < 1 or $mo < 0 or $d < 0 or $h < 0 or $h > 23 or $mi < 0 or $mi > 59 or $sec < 0 or
        $sec > 59 or not validDate($y, $mo, $d)) {
        fail($bad, $path);
    }
    def rest as string init $text[19..];
    def nanos as int init 0;
    if (strings.startsWith($rest, ".")) {
        def end as int init 1;
        while ($end < len($rest) and isDigit($rest[$end..$end + 1])) {
            $end = $end + 1;
        }
        $nanos = fractionNanos($rest[1..$end]);
        if ($nanos < 0) {
            fail($bad, $path);
        }
        $rest = $rest[$end..];
    }
    def offset as int init 0;
    if ($rest != "Z") {
        if (len($rest) != 6 or ($rest[0..1] != "+" and $rest[0..1] != "-") or $rest[3..4] != ":") {
            fail($bad, $path);
        }
        def oh as int init digitsValue($rest[1..3]);
        def om as int init digitsValue($rest[4..6]);
        if ($oh < 0 or $oh > 23 or $om < 0 or $om > 59) {
            fail($bad, $path);
        }
        $offset = $oh * 3600 + $om * 60;
        if ($rest[0..1] == "-") {
            $offset = -$offset;
        }
    }
    def seconds as int init daysFromCivil($y, $mo, $d) * 86400 + $h * 3600 + $mi * 60 + $sec -
        $offset;
    if ($seconds < TIMESTAMP_MIN or $seconds > TIMESTAMP_MAX) {
        fail("Timestamp \"{$text}\" is outside 0001-01-01 to 9999-12-31", $path);
    }
    return [$seconds, $nanos];
}

/**
 * Parse a Duration: an optional `-`, seconds, 0 to 9 fraction digits, `s`.
 *
 * @param text {string} the duration
 * @param path {string} where
 * @return {list of int} `[seconds, nanos]`, both carrying the sign
 */
func parseDuration(text as string, path as string) as list of int {
    def bad as string init "Duration expects seconds like 1.5s, got \"{$text}\"";
    if (not strings.endsWith($text, "s")) {
        fail($bad, $path);
    }
    def body as string init $text[..len($text) - 1];
    def negative as bool init strings.startsWith($body, "-");
    if ($negative) {
        $body = $body[1..];
    }
    def whole as string init $body;
    def nanos as int init 0;
    def dot as int init strings.indexOf($body, ".");
    if ($dot >= 0) {
        $whole = $body[..$dot];
        $nanos = fractionNanos($body[$dot + 1..]);
        if ($nanos < 0) {
            fail($bad, $path);
        }
    }
    if (len($whole) > 12) {
        fail("Duration \"{$text}\" is outside +-{DURATION_MAX}s", $path);
    }
    def seconds as int init digitsValue($whole);
    if ($seconds < 0) {
        fail($bad, $path);
    }
    if ($seconds > DURATION_MAX) {
        fail("Duration \"{$text}\" is outside +-{DURATION_MAX}s", $path);
    }
    if ($negative) {
        return [-$seconds, -$nanos];
    }
    return [$seconds, $nanos];
}

/**
 * Encode the special form of a well-known type.
 *
 * @param s {Schema} the schema
 * @param md {MessageDesc} the type
 * @param v {json.Value} its special form
 * @param o {Options} the options
 * @param depth {int} its nesting
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {list of wire.Field} the message's fields
 */
func encodeWellKnown(
    s as Schema,
    md as MessageDesc,
    v as json.Value,
    o as Options,
    depth as int,
    limit as int,
    path as string) as list of wire.Field {
    def t as string init json.typeOf($v);
    if (lists.contains(WRAPPERS, $md.name)) {
        return encodePlain($s, $md, json.set(json.map(), "/value", $v), $o, $depth, $limit, $path);
    }
    def out as list of wire.Field;
    match ($md.name) {
        when "google.protobuf.Timestamp", "google.protobuf.Duration" {
            if ($t != "string") {
                fail("{$md.name} expects a string, got {$t}", $path);
            }
            def sn as list of int;
            if ($md.name == "google.protobuf.Timestamp") {
                $sn = parseTimestamp(json.asString($v), $path);
            } else {
                $sn = parseDuration(json.asString($v), $path);
            }
            if ($sn[0] != 0) {
                $out[] = wire.varintField(1, $sn[0]);
            }
            if ($sn[1] != 0) {
                $out[] = wire.varintField(2, $sn[1]);
            }
            return $out;
        }
        when "google.protobuf.FieldMask" {
            if ($t != "string") {
                fail("FieldMask expects a string, got {$t}", $path);
            }
            def text as string init json.asString($v);
            if ($text == "") {
                return $out;
            }
            for (def p in strings.split($text, ",")) {
                def snake as string init maskFromJson($p);
                if ($snake == "" or maskToJson($snake) != $p) {
                    fail("FieldMask path \"{$p}\" is not lowerCamelCase", $path);
                }
                $out[] = wire.stringField(1, $snake);
            }
            return $out;
        }
        when "google.protobuf.Struct" {
            if ($t != "map") {
                fail("Struct expects an object, got {$t}", $path);
            }
            for (def k in json.keys($v)) {
                def entry as list of wire.Field init [
                    wire.stringField(1, $k),
                    wire.messageField(
                        2,
                        encodeValue(
                            $s,
                            json.get($v, pointer($k)),
                            $depth + 1,
                            $limit,
                            $path + "[\"" + $k + "\"]"))
                ];
                $out[] = wire.messageField(1, $entry);
            }
            return $out;
        }
        when "google.protobuf.ListValue" {
            if ($t != "list") {
                fail("ListValue expects a list, got {$t}", $path);
            }
            for (def i in 0..json.length($v)) {
                $out[] = wire.messageField(
                    1,
                    encodeValue(
                        $s,
                        json.get($v, "/" + convert.toString($i)),
                        $depth + 1,
                        $limit,
                        $path + "[" + convert.toString($i) + "]"));
            }
            return $out;
        }
        when "google.protobuf.Value" { return encodeValue($s, $v, $depth, $limit, $path); }
    }
    return encodeAny($s, $md, $v, $o, $depth, $limit, $path);
}

/**
 * Encode any JSON value as a google.protobuf.Value.
 *
 * @param s {Schema} the schema
 * @param v {json.Value} the value
 * @param depth {int} its nesting
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {list of wire.Field} the Value's fields
 */
func encodeValue(
    s as Schema,
    v as json.Value,
    depth as int,
    limit as int,
    path as string) as list of wire.Field {
    checkDepth($depth, $limit, $path);
    def o as Options;
    match (json.typeOf($v)) {
        when "null" { return [wire.varintField(1, 0)]; }
        when "int", "float" { return [wire.fixed64Field(2, jsonFloatBits($v, "double", $path))]; }
        when "string" { return [wire.stringField(3, json.asString($v))]; }
        when "bool" { return [wire.boolField(4, json.asBool($v))]; }
        when "map" {
            return [
                wire.messageField(
                    5,
                    encodeWellKnown(
                        $s,
                        messageType($s, "google.protobuf.Struct"),
                        $v,
                        $o,
                        $depth + 1,
                        $limit,
                        $path))
            ];
        }
    }
    return [
        wire.messageField(
            6,
            encodeWellKnown(
                $s,
                messageType($s, "google.protobuf.ListValue"),
                $v,
                $o,
                $depth + 1,
                $limit,
                $path))
    ];
}

/**
 * Encode a google.protobuf.Any from `{"@type": url, ...}`.
 *
 * @param s {Schema} the schema
 * @param md {MessageDesc} the Any type
 * @param v {json.Value} the object
 * @param o {Options} the options
 * @param depth {int} its nesting
 * @param limit {int} the nesting limit
 * @param path {string} where
 * @return {list of wire.Field} the Any's fields
 */
func encodeAny(
    s as Schema,
    md as MessageDesc,
    v as json.Value,
    o as Options,
    depth as int,
    limit as int,
    path as string) as list of wire.Field {
    def t as string init json.typeOf($v);
    if ($t != "map") {
        fail("Any expects an object, got {$t}", $path);
    }
    def out as list of wire.Field;
    if (json.length($v) == 0) {
        return $out;
    }
    if (json.typeOf($v, "/@type") != "string") {
        fail("Any expects a string \"@type\"", $path);
    }
    def url as string init json.asString($v, "/@type");
    def inner as MessageDesc init anyType($s, $url, $path);
    def where as string init $path + "(" + $inner.name + ")";
    def rest as json.Value init json.remove($v, "/@type");
    def fields as list of wire.Field;
    if (isWellKnown($inner.name)) {
        if (json.length($rest) != 1 or not json.has($rest, "/value")) {
            fail("Any of {$inner.name} expects exactly \"@type\" and \"value\"", $path);
        }
        $fields = encodeMessage(
            $s,
            $inner,
            json.get($rest, "/value"),
            $o,
            $depth + 1,
            $limit,
            $where);
    } else {
        $fields = encodeMessage($s, $inner, $rest, $o, $depth + 1, $limit, $where);
    }
    $out[] = wire.stringField(1, $url);
    def value as bytes init wire.encode($fields);
    if (len($value) > 0) {
        $out[] = wire.bytesField(2, $value);
    }
    return $out;
}
