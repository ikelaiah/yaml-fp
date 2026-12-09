# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).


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
