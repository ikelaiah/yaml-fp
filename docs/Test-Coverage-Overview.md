# Test Coverage Overview

yaml-fp v0.3.0 covers the reader, scanner and parser.

## Project suite

The FPCUnit project contains 73 tests:

- **Scaffold:** version constants, `EYAMLParserException` message, `Reason`, `Line`, `Column`, `Mark`, and the exception hierarchy.
- **Reader (spec chapter 5):** UTF-8 BOM removal; UTF-16LE/BE and UTF-32LE/BE with and without a BOM; surrogate pairs; unpaired surrogates, invalid and overlong UTF-8, encoded surrogates, truncated sequences and control characters rejected with line and column; encoding detection.
- **Structure (chapter 6):** empty and comment-only streams, block indentation, indentless sequences, tabs rejected as indentation or before block indicators but accepted as separators and after indentation spaces, comments that must follow whitespace, plain line folding, CRLF input, UTF-16 input.
- **Directives and properties (6.8–6.9):** `%YAML`, `%TAG`, reserved directives, malformed directives, `%` inside a document as content, anchors (including `:` in names), aliases, shorthand, verbatim, local and non-specific tags, URI escapes, malformed tags and anchors.
- **Flow styles (chapter 7):** double-quoted escapes (`\x`, `\u`, `\U`, `\_`, `\/`), escaped line breaks and folding, single quotes, unterminated and malformed quoted scalars, under-indented or tab-indented continuation lines, document markers inside quotes, plain scalars with `:`, `-`, `?` in flow, flow mappings and pairs, `{"a":1}` adjacent values, multi-line keys in flow mappings, flow indentation inside blocks.
- **Block scalars (8.1):** literal and folded content, more-indented lines, strip/clip/keep chomping, indentation indicators, last line ended by the end of input, top-level content at column 0, invalid headers, over-indented leading empty lines, tab-indented lines.
- **Block collections (8.2):** compact nested sequences and mappings, explicit keys, empty values, values and entries in invalid contexts, missing `:`, reserved indicators.
- **Documents (chapter 9):** multiple documents, `---` and `...` markers, block scalars ending at a marker.
- **Parser events:** streams and documents (implicit, explicit, empty), block and indentless collections, empty keys and values, flow pairs (`[a: b]`, `[: c]`, `{: v}`), flow collections as keys, tag resolution (`!!`, `!`, `!local`, verbatim, `%TAG` handles), anchors and aliases on scalars and collections.
- **Parser errors:** undefined aliases (also across documents), undefined tag handles, duplicate `%YAML` and `%TAG`, unsupported `%YAML` major version, directives without `---`, content after `...`, block collections on the `---` line, unclosed and mismatched flow collections, misplaced block nodes.
- **Positions:** token and event start/end line, column and byte offset; error positions; `Peek` does not consume.

The Debug build runs with `heaptrc`; the gate requires zero errors, zero failures and zero unfreed blocks. CI enforces the leak check on Windows, on Linux whenever heaptrc prints its report, and in the experimental macOS job.

## Official conformance suite

`tests/conformance/YAMLTestSuite.lpr` runs the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) `data-2022-01-17` event cases:

- 308/308 valid cases produce exactly the events in `test.event`.
- 94/94 cases with an `error` file raise `EYAMLParserException`.
- `known-failures.txt` is empty. A listed case that passes fails the run.

CI fetches the pinned suite (commit verified) and runs it on Linux and Windows. JSON (`in.json`) checks arrive with M3, emitter checks with M4. Details: [tests/conformance/README.md](../tests/conformance/README.md).

## Fuzzing

`tests/fuzz/FuzzParser.lpr` runs the scanner and the parser on:

- every prefix of an 18-document corpus plus 54,000 random mutations;
- with the suite path given (as in CI), every prefix of every suite `in.yaml` plus 200 mutations each.

That is 153,562 inputs in CI, built with range and overflow checks and heaptrc. Every input must parse or raise `EYAMLParserException`; any other exception, a runaway token or event stream, or a leak fails the run.

## Repository checks

`scripts/check-release-metadata.sh` runs in CI. It checks that the package version, `YAMLFPVersion`, README badge, newest changelog entry, conformance README and documented test counts agree, and that no compiled files are tracked. On a release tag it also requires the release notes.
