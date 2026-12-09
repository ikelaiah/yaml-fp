# Test Coverage Overview

yaml-fp v0.2.0 covers the reader and scanner.

## Project suite

The FPCUnit project contains 57 tests:

- **Scaffold:** version constants, `EYAMLParserException` message, `Reason`, `Line`, `Column`, `Mark`, and the exception hierarchy.
- **Reader (spec chapter 5):** UTF-8 BOM removal; UTF-16LE/BE and UTF-32LE/BE with and without a BOM; surrogate pairs; unpaired surrogates, invalid and overlong UTF-8, encoded surrogates, truncated sequences and control characters rejected with line and column; encoding detection.
- **Structure (chapter 6):** empty and comment-only streams, block indentation, indentless sequences, tabs rejected as indentation but accepted as separators, comments that must follow whitespace, plain line folding, CRLF input, UTF-16 input.
- **Directives and properties (6.8–6.9):** `%YAML`, `%TAG`, reserved directives, malformed directives, `%` inside a document as content, anchors (including `:` in names), aliases, shorthand, verbatim, local and non-specific tags, URI escapes, malformed tags and anchors.
- **Flow styles (chapter 7):** double-quoted escapes (`\x`, `\u`, `\U`, `\_`, `\/`), escaped line breaks and folding, single quotes, unterminated and malformed quoted scalars, under-indented continuation lines, document markers inside quotes, plain scalars with `:`, `-`, `?` in flow, flow mappings and pairs, `{"a":1}` adjacent values, multi-line keys in flow mappings, flow indentation inside blocks.
- **Block scalars (8.1):** literal and folded content, more-indented lines, strip/clip/keep chomping, indentation indicators, missing final line break, top-level content at column 0, invalid headers and over-indented leading empty lines.
- **Block collections (8.2):** compact nested sequences and mappings, explicit keys, empty values, values and entries in invalid contexts, missing `:`, reserved indicators.
- **Documents (chapter 9):** multiple documents, `---` and `...` markers, block scalars ending at a marker.
- **Positions:** token start/end line, column and byte offset; error positions.

The Debug build runs with `heaptrc`; the gate requires zero errors, zero failures and zero unfreed blocks. CI enforces the leak check on Windows, on Linux whenever heaptrc prints its report, and in the experimental macOS job.

## Scanner fuzzing

`tests/fuzz/FuzzScanner.lpr` feeds every prefix of an 18-document corpus plus 54,000 random mutations (54,441 inputs) to the scanner, built with range and overflow checks. Every input must scan or raise `EYAMLParserException`; any other exception or a runaway token stream fails the run. CI runs it on Linux and Windows.

## Official conformance suite

Planned for milestone M2: the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) event, JSON and error cases, pinned to a data release.

## Repository checks

`scripts/check-release-metadata.sh` runs in CI. It checks that the package version, `YAMLFPVersion`, README badge, newest changelog entry and documented test counts agree, and that no compiled files are tracked. On a release tag it also requires the release notes.
