# Test Coverage Overview

yaml-fp v1.1.1 covers reading (reader, scanner, parser, composer, resolver), writing (serializer, emitter, document stream output) and the JSON bridge.

## Project suite

The FPCUnit project contains 140 tests:

- **Scaffold:** version constants, `EYAMLParserException` message, `Reason`, `Line`, `Column`, `Mark`, and the exception hierarchy.
- **Reader (spec chapter 5):** UTF-8 BOM removal; UTF-16LE/BE and UTF-32LE/BE with and without a BOM; surrogate pairs; unpaired surrogates, invalid and overlong UTF-8, encoded surrogates, truncated sequences and control characters rejected with line and column; encoding detection.
- **Scanner (chapters 6–9):** indentation, tabs, comments, directives, anchors, aliases, tags, flow and block collections, quoted, plain, literal and folded scalars, document markers, token positions.
- **Parser events:** streams and documents, block and indentless collections, empty keys and values, flow pairs, flow collections as keys, tag resolution, anchors and aliases; errors for undefined aliases and tag handles, bad directives, content after `...`, block collections on the `---` line, unclosed flow collections; `Peek`; implicit keys up to 60 levels deep, which insert a token at the front of a growing queue.
- **Lookups:** keys, indexes, integer steps into mappings, missing steps, the empty path, defaults for missing and null values, type errors that name the path and position, unsupported path step types.
- **Resolver:** Core schema null, boolean, integer and float forms (and YAML 1.1 forms that stay strings); JSON schema, including rejected plain scalars; Failsafe schema; explicit tags (`!!str`, `!!int`, `!!float`, local, non-specific) and `ResolvedTag`.
- **Conversions:** octal and hexadecimal integers, `Int64` limits, out-of-range integers (string kept, float conversion), floats with leading dots, exponents, `.inf`, `-.Inf`, `.nan`, integer widening.
- **Composer:** anchors, aliases, redefined anchors, recursive aliases, "billion laughs" input without expansion, multi-document streams with directives and markers, single-document parse rejecting a second document, empty input, duplicate keys (linear and hashed checks, tags, empty keys, `AllowDuplicateKeys`), `MaxDepth`, invalid input freeing partial trees.
- **Node API:** mapping `Add`, `Append`, `Find`, `IndexOf`, `Remove`, `Delete`, `Clear`, enumeration order, complex keys; sequence `Add`, `Insert`, `Delete`, range errors; ownership when `Add` or `Insert` raises; positions, styles and flow flags; document root replacement; `TYAMLStream.Extract`; files, streams and missing files.
- **Writing:** documents, nodes and streams; strings that look like other types quoted, other kinds kept plain or tagged; plain where safe (URLs, inner indicators, Unicode) and quoted where not (indicators, `: `, ` #`, edge white space, document markers); double-quoted escapes for controls, NEL, LS, PS, BOM and C1 characters; tabs; literal blocks with chomping and indentation indicators; folding at the line width; `Indent`, `IndentSequences`, `LineWidth 0`, `PreserveStyle` off; flow collections and wrapping; empty collections and nulls; anchors, aliases and alias keys; alias errors; shorthand, local, verbatim and `%TAG` tags with escaping; directives and document markers; complex and over-long keys; the event emitter and its order checks; invalid UTF-8 and anchor names; files and streams; style round trips; deep nesting.
- **Builders:** `YAMLMapping`/`YAMLSequence` from Pascal values, nested builders, `nil` as null, strings that keep their meaning when written; argument errors (odd count, pointers, non-node objects, duplicate keys) free every node passed.
- **Floats:** shortest text that reads back exactly (`100.0`, `1e-05`, `-0.0`, `.inf`); 20,000 random values round-trip through the Core and JSON schemas; out-of-range text reads as infinity or zero. CI runs the tests on x87 targets (Linux x86-64) too.
- **Lookups without exceptions:** `TryGetString`, `TryGetInteger`, `TryGetFloat`, `TryGetBoolean`, `TryGetDateTime` on documents and nodes.
- **Merge keys:** `<<` with one mapping or a list, own keys winning, nested and self merges, 30 levels each merging twice, `!!merge`, quoted `<<` left alone, built mappings, `MergeKeys` off.
- **Error snippets:** the source line and a caret for scanner, parser and composer errors; tabs, multi-byte characters and long lines.
- **Timestamps:** dates, times with fractions and zones, blanks before the zone, invalid forms; `AsDateTime`, `GetDateTime`, `YAMLDateTime`.
- **JSON:** `YAMLToJSON` (indented and one line), keys from scalars, merge keys applied, values with no JSON form, the alias expansion limit, `JSONToYAML`, Unicode escapes, `TJSONData` round trips; `MaxInputBytes`; the JSON text reader (strict RFC 8259 errors with positions, surrogate pairs, numbers kept as written, `"<<"` kept as a key, duplicate keys past 32 members, the depth limit).

The Debug build uses `heaptrc`. Windows requires a report with zero unfreed blocks. On Linux, CI checks the count when a report is available and warns when it is missing. The experimental macOS job runs the project tests with range, overflow and I/O checks.

## Official conformance suite

`tests/conformance/YAMLTestSuite.lpr` runs the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) `data-2022-01-17`:

- 308/308 valid cases produce exactly the events in `test.event` and compose into documents.
- 279/279 `in.json` files equal the composed documents.
- 308/308 valid cases, written back from their events and from their node trees, re-read to exactly the same events; writing again gives the same text.
- Writing those node trees to a stream produces the same bytes as writing them to text.
- 308/308 keep their meaning when written with `PreserveStyle` off.
- 295/295 `out.yaml` and `emit.yaml` reference files mean the same as `in.yaml`.
- 279/279 `YAMLToJSON` outputs equal `in.json`.
- 94/94 cases with an `error` file raise `EYAMLParserException`.
- `known-failures.txt` is empty. A listed case that passes fails the run.
- Linux and Windows CI require a dedicated `heaptrc` report with zero unfreed blocks.

CI fetches and verifies the pinned suite commit, then runs it on Linux and Windows. [Conformance guide](https://github.com/ikelaiah/yaml-fp/blob/main/tests/conformance/README.md)

## Fuzzing

`tests/fuzz/FuzzParser.lpr` runs the scanner, parser and composer on every input, calls every accessor on the resulting nodes, converts each document to JSON and back, and writes back every input that parses:

- every prefix of a 20-document corpus plus 60,000 random mutations;
- with the suite path given (as in CI), every prefix of every suite `in.yaml` plus 200 mutations each.

That is 159,800 inputs in Linux and Windows CI, built with range and overflow checks and `heaptrc`. Every input must parse or raise `EYAMLParserException`. The run fails on an unexpected exception, a runaway token or event stream, or a missing or nonzero leak report. Every input that parses must write back, from its events and from its node tree, to text that re-reads to the same events, and its normalized output must read. JSON written for a document must come back through `JSONTextToYAML` as YAML that parses.

## Examples and benchmark

CI builds every project in `examples/` in Release mode and runs it; a failing example fails the build. It also runs `bench/Benchmark` on 1 MB.

## Repository checks

`scripts/check-release-metadata.sh` runs in CI. It checks that the package version, `YAMLFPVersion`, README badge, newest changelog entry, conformance README and documented test counts agree, and that no compiled files are tracked. On a release tag it also requires the release notes.
