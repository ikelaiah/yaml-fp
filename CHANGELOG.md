# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).


### v1.1.5 - 2026-12-28

- Readers can switch between Classic, Paper, E-ink and Glassmorphic in the documentation header. Classic remains the default.

### v1.1.4 - 2026-12-28

- Use DocSprout 1.21.3 for both the published documentation and local builds. The Pascal API and YAML processing behavior are unchanged.

### v1.1.3 - 2026-12-11

- Start with a standalone Free Pascal program and look up API contracts in the versioned documentation.
- The Lazarus configuration example reports a missing or invalid server mapping and preserves existing URL, release, and message values.

### v1.1.2 - 2026-12-11

- Clarify how YAMLStar and FPC `fcl-yaml` work with JSON and how to check the meaning of unquoted YAML scalars.

### v1.1.1 - 2026-12-11

- Describe the YamlPuller and Yaml.Json.Parser.pas workflows in their own terms. Link to the FPC 3.2.2 package tree to clarify when `fcl-yaml` is available.

### v1.1.0 - 2026-12-11

- Follow a runnable config from the Quick start through tokens, events, the node tree, and emitted YAML.
- Write completed documents directly to a caller-owned stream with `SerializeYAMLAllToStream` or the stream constructor of `TYAMLEmitter`.
- Compare stream output with text output across the conformance suite. The project suite has 140 tests.
- Report conformance and fuzz leaks in dedicated CI logs and benchmark small configs, large single documents, and mapping lookups.
- Publish the searchable, versioned documentation with DocSprout on GitHub Pages.

### v1.0.0 - 2026-12-11

- First tagged release. The entries below, v0.1.0 to v0.6.0, were development milestones and were never tagged.
- No API changes since v0.6.0.
- README: logo, a class diagram of the node tree, and sections on output format, memory management, the API and YAML 1.2 behaviour.
- Header comments on every public routine and property.
- Added `docs/Release-Notes-v1.0.0.md` and `docs/Release-Checklist-v1.0.0.md`.
- The project suite has 137 tests.

### v0.6.0 - Usability and JSON (unreleased)

- Added builders to the `YAML` facade: `YAMLMapping([Key, Value, ...])` and `YAMLSequence([...])` from Pascal values, plus `YAMLString`, `YAMLInteger`, `YAMLFloat`, `YAMLBoolean`, `YAMLNull` and `YAMLDateTime`. Bad arguments free every node passed.
- Added `TryGetString`, `TryGetInteger`, `TryGetFloat`, `TryGetBoolean` and `TryGetDateTime` on documents and nodes.
- Added timestamps: `AsDateTime`, `GetDateTime`, and `YAMLTextToDateTime`/`YAMLDateTimeToText` in `YAML.Resolver`.
- Added merge keys (`<<`): lookups follow them, own keys win; `TYAMLParseOptions.MergeKeys` turns them off.
- Added `TYAMLParseOptions.MaxInputBytes`.
- Added `EYAMLParserException.Snippet`: the source line with a caret under the problem.
- Added `YAMLFloatToText`: floats are written as the shortest text that reads back exactly.
- Added `YAML.JSON` (fcl-json): `YAMLToJSON`, `YAMLToJSONData`, `YAMLTextToJSON`, `JSONToYAML`, `JSONTextToYAML`, with an alias expansion limit. 279/279 suite `in.json` files match its output. `JSONTextToYAML` reads JSON text itself (strict RFC 8259): fcl-json loses characters on Unix programs without `cwstring`.
- Float text conversions mask FPU exceptions: on x87 targets an out-of-range value raised `EOverflow`; it now reads as infinity.
- Reading is about 1.7 times faster: the scanner and parser fill tokens and events in place instead of copying records with strings; input validation has an ASCII fast path.
- Added seven example projects in `examples/`, built and run in CI, and `bench/Benchmark.lpr`, with results in the README.
- The fuzzer now converts every document to JSON and back.
- Added usability, JSON and token queue tests (137 tests in total).

### v0.5.0 - Writing YAML (unreleased)

- Added `YAML.Emitter`: `TYAMLEmitter` writes events as YAML; `EmitYAMLEvents` writes a whole event stream.
- Added `YAML.Serializer` and, in the `YAML` facade, `SerializeYAML` (document, node or stream), `SerializeYAMLToFile` and `SerializeYAMLToStream`, with `TYAMLEmitOptions` (`Indent`, `LineWidth`, `IndentSequences`, `PreserveStyle`, `Schema`).
- Round trips keep key order, scalar styles, flow or block layout, anchors, tags, directives and document markers.
- Strings that would read back as another type are quoted; other kinds that the schema would not recognise get a tag.
- Added `yssAny`, the new default style of `TYAMLScalar.Create`: the emitter writes plain, quoted or a `|` block as fits.
- Added `ParseYAMLEvents` and `TYAMLEventArray` to `YAML.Parser`.
- The yaml-test-suite runner now writes every valid case back (from events and from node trees) and requires identical events and stable text; output with `PreserveStyle` off must keep the meaning; `out.yaml` and `emit.yaml` must mean the same as `in.yaml`.
- The fuzzer now writes back every input that parses and requires identical events.
- Added docs/Architecture.md: a guided tour with diagrams and a worked example.
- Added emitter tests (115 tests in total).

### v0.4.0 - Node Tree (unreleased)

- Added the node tree in `YAML.Types`: `TYAMLScalar`, `TYAMLSequence`, `TYAMLMapping` (ordered, any key type), `TYAMLAlias`, `TYAMLDocument`, `TYAMLStream`, with `for..in` support.
- Added `ParseYAML`, `ParseYAMLFromFile`, `ParseYAMLFromStream` and the `ParseYAMLAll` variants to the `YAML` facade, with `TYAMLParseOptions` (schema, `MaxDepth`, `AllowDuplicateKeys`).
- Added typed path lookups on documents and nodes: `GetString`, `GetInteger`, `GetFloat`, `GetBoolean` with defaults, `GetMapping`, `GetSequence`, `FindPath`. Errors name the path and position.
- Added `YAML.Resolver`: YAML 1.2 Core (default), JSON and Failsafe schemas; `Int64` integers with `0x`/`0o`; floats with `.inf`/`.nan`.
- Added `YAML.Composer`: aliases point at anchored nodes without copying; duplicate keys and nesting beyond 512 levels are rejected by default.
- The yaml-test-suite runner now also composes every case and compares 279/279 `in.json` files; the full suite runs leak-free under heaptrc.
- The fuzzer now composes every input and calls every accessor (159,800 inputs in CI).
- Added `TYAMLScanner.Skip`; the scanner reuses its text buffers.
- Added node tree tests (94 tests in total).

### v0.3.0 - Parser and Conformance (unreleased)

- Added `YAML.Parser`: the streaming event API (`TYAMLParser`, `TYAMLEvent`) with `Next` and `Peek`, plus `YAMLEventToText` and `YAMLEventsToText` in the yaml-test-suite notation.
- Parser rules beyond libyaml: bare documents after `...`, empty keys (`: a`, `[: a]`, `{: a}`), undefined aliases and tag handles rejected, duplicate `%YAML`/`%TAG` rejected, `%YAML` major version must be 1, no block collection on the `---` line, no content after `...` on the same line.
- Added the yaml-test-suite runner (`data-2022-01-17`): 308/308 valid event cases and 94/94 error cases pass, with an empty `known-failures.txt`. CI fetches the pinned suite and runs it on Linux and Windows.
- Scanner fixes found by the suite: tabs before block indicators and in quoted or block scalar indentation rejected; tabs after indentation spaces accepted; the end of input ends a block scalar's last line like a line break.
- Replaced the scanner fuzz harness with `FuzzParser`, which also fuzzes the parser and every suite input (153,562 inputs in CI).
- Added parser tests and new scanner checks (73 tests in total).

### v0.2.0 - Reader and Scanner (unreleased)

- Added `YAML.Reader`: detects UTF-8, UTF-16LE/BE and UTF-32LE/BE (with or without a byte order mark), strips the BOM, and rejects invalid UTF-8, unpaired surrogates, truncated input, C0 control characters and U+FFFE/U+FFFF with line and column.
- Added `YAML.Scanner`: turns YAML 1.2.2 text into tokens: directives, document markers, block and flow collections, anchors, aliases, tags (with URI escapes), and plain, quoted, literal and folded scalars with escapes, line folding, chomping and indentation indicators.
- YAML 1.2.2 behaviour beyond libyaml: multi-line keys in flow mappings, `{"a":1}` adjacent values, plain scalars starting with `-`, `?` or `:`, top-level block scalars at column 0, spec-based tab and indentation checks, comments that must follow whitespace.
- Added `TYAMLScalarStyle` and `TYAMLTextBuffer` to `YAML.Types`.
- Added 53 reader and scanner tests (57 tests in total) and a scanner fuzz harness run in CI.

### v0.1.0 - Project Scaffold (unreleased)

- Added the `YAML` facade unit with `YAMLFPVersion` and `YAMLSpecVersion`.
- Added `YAML.Types`: `TYAMLMark`, `EYAMLException`, `EYAMLParserException` (with `Line`, `Column`, `Reason`) and `EYAMLEmitterException`.
- Added the Lazarus package `packages/lazarus/yaml_fp.lpk`.
- Added the FPCUnit test runner with 4 tests.
- Added CI: Linux and Windows builds with a heaptrc leak gate, an experimental macOS job, example builds, a release-metadata check and a tag-driven release job.
- Added the roadmap, contributing guide, and issue and pull request templates.
