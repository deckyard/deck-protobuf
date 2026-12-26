# Writing messages

`encode` takes what `decode` writes and the other forms ProtoJSON allows:
`.proto` field names as well as JSON names, integers as numbers or strings,
floats as strings, URL-safe or unpadded base64, enum numbers, timestamps with
an offset (`"2026-12-09T07:30:00+01:00"`). `null` means the field is absent
(for a `Value` field it is JSON null). Fields go out by field number,
repeated scalars packed as the schema says.

It refuses a key the type does not have, a field given under both of its
names, two members of one oneof, a value of the wrong JSON type or out of
range, an unknown enum name, and a missing proto2 `required` field.
