# Errors

| Kind | Thrown for |
|---|---|
| `"protoschema"` | data that does not fit the schema, or a schema the deck cannot use: a `SchemaError` |
| `"protobuf"` | malformed wire data, invalid UTF-8 in a string, a 32-bit value out of range (core `protobuf`'s `ProtobufError`) |
| `"json"` | malformed JSON text given to `fromJson` |
| `"limit"` | messages nested deeper than `Options.maxDepth`; more values than `Options.maxElements`; core's field budget; `json`'s node caps |

`SchemaError{kind, message, path}` names the place in `path`: the type, then
the field path (`shop.v1.Order.items[2].sku`).

```jennifer
try {
    def wire as bytes init protobuf.fromJson($s, "shop.v1.Order", $text);
} catch (e) {
    if ($e.kind == protobuf.ERROR_KIND) {
        def se as protobuf.SchemaError init $e;
        io.printf("%s at %s\n", $se.message, $se.path);
    } else {
        throw $e;
    }
}
```

Messages nest at most 100 levels by default (24 on `jennifer-tiny`); set
`Options.maxDepth` lower for untrusted input. `decode` reads at most 1,000,000
values into the repeated fields and maps of one message, nested ones included;
`Options.maxElements` sets another limit.
