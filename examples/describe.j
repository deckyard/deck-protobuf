#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * List the message types of a descriptor set, or decode a binary message
 * with it.
 *
 *   protoc --include_imports --descriptor_set_out=shop.pb shop.proto
 *   jennifer run examples/describe.j shop.pb                      # the types
 *   jennifer run examples/describe.j shop.pb shop.v1.Order o.bin  # one message
 *
 * Without arguments it describes examples/reading.proto, embedded.
 */
use encoding;
use fs;
use io;
use json;
use os;
use strings;

import "../src/protobuf.j" as pb;

def const SCHEMA as string init
    "Cv8BCh9nb29nbGUvcHJvdG9idWYvdGltZXN0YW1wLnByb3RvEg9nb29nbGUucHJvdG9idWYiOwoJVGltZXN0YW1w" +
    "EhgKB3NlY29uZHMYASABKANSB3NlY29uZHMSFAoFbmFub3MYAiABKAVSBW5hbm9zQoUBChNjb20uZ29vZ2xlLnBy" +
    "b3RvYnVmQg5UaW1lc3RhbXBQcm90b1ABWjJnb29nbGUuZ29sYW5nLm9yZy9wcm90b2J1Zi90eXBlcy9rbm93bi90" +
    "aW1lc3RhbXBwYvgBAaICA0dQQqoCHkdvb2dsZS5Qcm90b2J1Zi5XZWxsS25vd25UeXBlc2IGcHJvdG8zCrgDCg1y" +
    "ZWFkaW5nLnByb3RvEgdkZW1vLnYxGh9nb29nbGUvcHJvdG9idWYvdGltZXN0YW1wLnByb3RvIrICCgdSZWFkaW5n" +
    "EhYKBnNlbnNvchgBIAEoCVIGc2Vuc29yEjUKCHRha2VuX2F0GAIgASgLMhouZ29vZ2xlLnByb3RvYnVmLlRpbWVz" +
    "dGFtcFIHdGFrZW5BdBIWCgZ2YWx1ZXMYAyADKAFSBnZhbHVlcxIhCgR1bml0GAQgASgOMg0uZGVtby52MS5Vbml0" +
    "UgR1bml0EjQKBmxhYmVscxgFIAMoCzIcLmRlbW8udjEuUmVhZGluZy5MYWJlbHNFbnRyeVIGbGFiZWxzEh8KCHNl" +
    "cXVlbmNlGAYgASgDSABSCHNlcXVlbmNliAEBGjkKC0xhYmVsc0VudHJ5EhAKA2tleRgBIAEoCVIDa2V5EhQKBXZh" +
    "bHVlGAIgASgJUgV2YWx1ZToCOAFCCwoJX3NlcXVlbmNlKkAKBFVuaXQSFAoQVU5JVF9VTlNQRUNJRklFRBAAEhAK" +
    "DFVOSVRfQ0VMU0lVUxABEhAKDFVOSVRfUEVSQ0VOVBACYgZwcm90bzM=";

def set as bytes init encoding.fromText("base64", SCHEMA);
if (len(os.ARGS) > 1) {
    $set = fs.readBytes(os.ARGS[1]);
}
def s as pb.Schema init pb.loadDescriptorSet($set);

if (len(os.ARGS) == 4) {
    io.printf("%s\n", json.encodePretty(pb.decode($s, os.ARGS[2], fs.readBytes(os.ARGS[3]))));
    exit 0;
}

for (def name in pb.messageNames($s)) {
    io.printf("message %s\n", $name);
    def md as pb.MessageDesc init pb.messageType($s, $name);
    for (def f in $md.fields) {
        def kind as string init $f.kind;
        if ($f.typeName != "") {
            $kind = $f.typeName;
        }
        def notes as list of string;
        if ($f.isMap) {
            $notes[] = "map";
        } elseif ($f.repeated) {
            $notes[] = "repeated";
        }
        if ($f.packed) {
            $notes[] = "packed";
        }
        if ($f.oneof != "") {
            $notes[] = "oneof " + $f.oneof;
        } elseif ($f.presence) {
            $notes[] = "presence";
        }
        io.printf(
            "  %d|pad=3 %s %s (json %s) %s\n",
            $f.number,
            $kind,
            $f.name,
            $f.jsonName,
            strings.join($notes, ", "));
    }
}
for (def name in pb.enumNames($s)) {
    def e as pb.EnumDesc init pb.enumType($s, $name);
    def values as list of string;
    for (def v in $e.values) {
        $values[] = "{$v.name}={$v.number}";
    }
    io.printf("enum %s: %s\n", $name, strings.join($values, " "));
}
