# Getting a schema

The deck reads the compiled form of `.proto` files, a serialized
`FileDescriptorSet` (of the `google.protobuf` package):

```sh
protoc --include_imports --descriptor_set_out=shop.pb -I proto shop/v1/order.proto
buf build -o shop.pb      # the same, with buf
```

`--include_imports` puts the imported files into the set too; without it
a field that names an imported type (a `Timestamp`, a message of another
file) makes `loadDescriptorSet` throw. A gRPC server with reflection
hands out the same descriptors.

Files with `syntax = "proto2"` and `"proto3"` are read. An editions file
(`edition = "2023"`) is refused, as are message types with a proto2 `group`
when they are decoded or encoded. Extensions are skipped.

`messageNames`, `messageType`, `enumNames` and `enumType` show what a set
holds; `examples/describe.j` prints it.
