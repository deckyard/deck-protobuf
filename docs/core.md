# Next to core `protobuf`

The deck's alias, `protobuf`, is also the name of the core library. A program
that uses both renames one of them, the core library most simply:

```jennifer
use protobuf as wire;
import "@deckyard/protobuf/" as protobuf;

def frame as wire.DelimitedRead init wire.readDelimited($stream, 0);
def msg as json.Value init protobuf.decode($s, "demo.v1.Reading", $frame.data);
```

The table rows above name the well-known types without their package,
`google.protobuf`.
