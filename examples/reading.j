#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * A sensor reading through both directions: ProtoJSON to the binary wire
 * format and back, with a Timestamp, an enum, a map and a proto3 optional.
 *
 *   jennifer run examples/reading.j
 *
 * The schema is examples/reading.proto, embedded as the descriptor set
 * protoc writes for it (the command is in that file).
 */
use encoding;
use io;
use json;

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

def s as pb.Schema init pb.loadDescriptorSet(encoding.fromText("base64", SCHEMA));

def reading as string init '{
    "sensor": "greenhouse-2",
    "takenAt": "2026-12-09T07:30:00+01:00",
    "values": [21.5, 21.75],
    "unit": "UNIT_CELSIUS",
    "labels": {"row": "b", "bed": "4"},
    "sequence": "9007199254740993"
}';

def wire as bytes init pb.fromJson($s, "demo.v1.Reading", $reading);
io.printf("%d bytes on the wire: %s\n", len($wire), encoding.toText("hex", $wire));

# Back to ProtoJSON: the timestamp in UTC, the map keys sorted, the 64-bit
# integer as a string.
def msg as json.Value init pb.decode($s, "demo.v1.Reading", $wire);
io.printf("%s\n", json.encodePretty($msg));

# The value is an ordinary json.Value: change it and encode again.
$msg = json.set($msg, "/unit", "UNIT_PERCENT");
$msg = json.set($msg, "/values", json.list([55.0]));
def edited as bytes init pb.encode($s, "demo.v1.Reading", $msg);

# Defaults written, enums as numbers, the .proto field names.
def o as pb.Options;
$o.emitDefaults = true;
$o.enumsAsInts = true;
$o.protoNames = true;
io.printf("%s\n", json.encode(pb.decodeWith($s, "demo.v1.Reading", $edited, $o)));
