# Reading what comes out

| Protobuf | ProtoJSON |
|---|---|
| `int32`, `uint32`, `sint32`, `fixed32`, `sfixed32` | number |
| `int64`, `uint64`, `sint64`, `fixed64`, `sfixed64` | string of digits (`"-5"`, `"18446744073709551615"`) |
| `double`, `float` | number, or `"NaN"`, `"Infinity"`, `"-Infinity"` |
| `bool` | `true` / `false` |
| `string` | string |
| `bytes` | standard base64 with padding |
| enum | the value's name; an unknown number of a proto3 enum stays a number |
| message | object, keys in lowerCamelCase (the `json_name`) |
| `repeated` | list |
| `map<K, V>` | object; keys as strings, sorted |
| `Timestamp` | `"2026-12-09T06:30:00Z"`, UTC, 0, 3, 6 or 9 fraction digits |
| `Duration` | `"1.5s"`, `"-0.000000001s"` |
| `FieldMask` | `"name,origin.caption"` |
| `Struct`, `Value`, `ListValue` | any JSON |
| `NullValue` | `null` |
| the wrappers (`Int32Value`, `StringValue`, ...) | their value, or absent |
| `Any` | `{"@type": url, ...fields}`, or `{"@type": url, "value": ...}` around a well-known type |

A field is left out while it holds its default (`0`, `""`, `false`, the
first enum value, `[]`, `{}`), unless it has presence: a message field, a
oneof member, a proto3 `optional` field or any proto2 field is written
whenever it is set. Unknown fields on the wire are dropped, and so is an
unknown number of a proto2 enum.

An `Options` as the last argument changes that:

```jennifer
def o as protobuf.Options init protobuf.Options{
    emitDefaults: true,    # also the fields without presence that hold their default
    enumsAsInts: true,     # enum numbers instead of names
    protoNames: true       # the .proto field names (taken_at) instead of takenAt
};
def full as json.Value init protobuf.decode($s, "shop.v1.Order", $wire, $o);
```
