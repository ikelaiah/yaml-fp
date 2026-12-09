# Test Coverage Overview

yaml-fp v0.4.0 covers the reader, scanner, parser, composer and resolver.

## Project suite

The FPCUnit project contains 94 tests:

- **Scaffold:** version constants, `EYAMLParserException` message, `Reason`, `Line`, `Column`, `Mark`, and the exception hierarchy.
- **Reader (spec chapter 5):** UTF-8 BOM removal; UTF-16LE/BE and UTF-32LE/BE with and without a BOM; surrogate pairs; unpaired surrogates, invalid and overlong UTF-8, encoded surrogates, truncated sequences and control characters rejected with line and column; encoding detection.
- **Scanner (chapters 6–9):** indentation, tabs, comments, directives, anchors, aliases, tags, flow and block collections, quoted, plain, literal and folded scalars, document markers, token positions.
- **Parser events:** streams and documents, block and indentless collections, empty keys and values, flow pairs, flow collections as keys, tag resolution, anchors and aliases; errors for undefined aliases and tag handles, bad directives, content after `...`, block collections on the `---` line, unclosed flow collections; `Peek`.
- **Lookups:** keys, indexes, integer steps into mappings, missing steps, the empty path, defaults for missing and null values, type errors that name the path and position, unsupported path step types.
- **Resolver:** Core schema null, boolean, integer and float forms (and YAML 1.1 forms that stay strings); JSON schema, including rejected plain scalars; Failsafe schema; explicit tags (`!!str`, `!!int`, `!!float`, local, non-specific) and `ResolvedTag`.
- **Conversions:** octal and hexadecimal integers, `Int64` limits, out-of-range integers (string kept, float conversion), floats with leading dots, exponents, `.inf`, `-.Inf`, `.nan`, integer widening.
- **Composer:** anchors, aliases, redefined anchors, recursive aliases, "billion laughs" input without expansion, multi-document streams with directives and markers, single-document parse rejecting a second document, empty input, duplicate keys (linear and hashed checks, tags, empty keys, `AllowDuplicateKeys`), `MaxDepth`, invalid input freeing partial trees.
- **Node API:** mapping `Add`, `Append`, `Find`, `IndexOf`, `Remove`, `Delete`, `Clear`, enumeration order, complex keys; sequence `Add`, `Insert`, `Delete`, range errors; ownership when `Add` or `Insert` raises; positions, styles and flow flags; document root replacement; `TYAMLStream.Extract`; files, streams and missing files.

The Debug build runs with `heaptrc`; the gate requires zero errors, zero failures and zero unfreed blocks. CI enforces the leak check on Windows, on Linux whenever heaptrc prints its report, and in the experimental macOS job.

## Official conformance suite

`tests/conformance/YAMLTestSuite.lpr` runs the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) `data-2022-01-17`:

- 308/308 valid cases produce exactly the events in `test.event` and compose into documents.
- 279/279 `in.json` files equal the composed documents.
- 94/94 cases with an `error` file raise `EYAMLParserException`.
- `known-failures.txt` is empty. A listed case that passes fails the run.
- The run uses heaptrc and must end with 0 unfreed blocks.

CI fetches the pinned suite (commit verified) and runs it on Linux and Windows. Emitter checks arrive with M4. Details: [tests/conformance/README.md](../tests/conformance/README.md).

## Fuzzing

`tests/fuzz/FuzzParser.lpr` runs the scanner, parser and composer on every input, then calls every accessor on the resulting nodes:

- every prefix of a 20-document corpus plus 60,000 random mutations;
- with the suite path given (as in CI), every prefix of every suite `in.yaml` plus 200 mutations each.

That is 159,800 inputs in CI, built with range and overflow checks and heaptrc. Every input must parse or raise `EYAMLParserException`; any other exception, a runaway token or event stream, or a leak fails the run.

## Repository checks

`scripts/check-release-metadata.sh` runs in CI. It checks that the package version, `YAMLFPVersion`, README badge, newest changelog entry, conformance README and documented test counts agree, and that no compiled files are tracked. On a release tag it also requires the release notes.
