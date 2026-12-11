# yaml-fp v1.1.0

## Highlights

- Write YAML documents to a caller-owned `TStream` as each document completes. Use `SerializeYAMLAllToStream` for document collections or the stream constructor of `TYAMLEmitter` for events.
- Follow a runnable Free Pascal example through the parser and emitter. The guide shows the YAML it produces and the diagnostic from a duplicate mapping key.
- Read the online documentation, including the architecture diagrams, library comparison, API guide, and test coverage. [yaml-fp documentation](https://ikelaiah.github.io/yaml-fp/)

## Compatibility and verification

The library targets Free Pascal 3.2.2 or later. The Lazarus package and example projects target Lazarus 4.8 or later. The stream API adds an output option alongside the existing string-returning and single-document APIs.

The project suite contains 140 tests. The pinned yaml-test-suite has 308 valid and 94 invalid cases. The conformance runner checks byte parity between the stream writer and the text writer on all 308 valid cases. [Coverage and test methods](https://ikelaiah.github.io/yaml-fp/1.1.0/Test-Coverage-Overview.html)
