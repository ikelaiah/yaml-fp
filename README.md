# yaml-fp

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Free Pascal](https://img.shields.io/badge/Free%20Pascal-3.2.2-blue.svg)](https://www.freepascal.org/)
[![Lazarus](https://img.shields.io/badge/Lazarus-4.8-orange.svg)](https://www.lazarus-ide.org/)
[![YAML](https://img.shields.io/badge/YAML-1.2.2-green.svg)](https://yaml.org/spec/1.2.2/)
[![CI](https://github.com/ikelaiah/yaml-fp/actions/workflows/ci.yml/badge.svg)](https://github.com/ikelaiah/yaml-fp/actions/workflows/ci.yml)
[![Version](https://img.shields.io/badge/Version-0.4.0-blueviolet.svg)](CHANGELOG.md)

A [YAML 1.2.2](https://yaml.org/spec/1.2.2/) parser and emitter for Free Pascal, written in plain Pascal.

> **Status: in development.** v0.4.0 reads YAML into a node tree with typed path lookups, and passes every event, JSON and error case of the official yaml-test-suite. Writing YAML arrives in the next milestone. See the [roadmap](docs/Roadmap.md).

Goals for v1.0:

- **Correct:** pass the official [yaml-test-suite](https://github.com/yaml/yaml-test-suite), with results published here.
- **Easy:** one unit, typed lookups by path with defaults, ordered `for..in`.
- **Faithful:** key order, scalar styles, anchors and tags survive a parse → emit round trip.
- **No dependencies:** only the FPC RTL. No libyaml, no DLLs.

## Contents

- [Quick start](#quick-start)
- [Reading values](#reading-values)
- [Event API](#event-api)
- [How it works](#how-it-works)
- [Error handling](#error-handling)
- [Installation](#installation)
- [Testing](#testing)
- [Contributing](#contributing)

## Event API

For large inputs: streams events without building a tree, so memory use does not grow with the document.

```pascal
uses
  YAML.Parser;

var
  Parser: TYAMLParser;
  Event: TYAMLEvent;
begin
  Parser := TYAMLParser.Create('name: yaml-fp' + LineEnding + 'tags: [fast, pure]');
  try
    repeat
      Event := Parser.Next;
      WriteLn(YAMLEventToText(Event));  // +STR, +DOC, +MAP, =VAL :name, ...
    until Event.Kind = yevStreamEnd;
  finally
    Parser.Free;
  end;
end.
```

Each `TYAMLEvent` carries `Kind`, `Value`, `Style`, `Anchor`, resolved `Tag`, `Flow`, and `StartMark`/`EndMark` positions.

## Quick start

`config.yaml`:

```yaml
server:
  host: localhost
  ports: [8080, 8081]
```

```pascal
uses
  YAML;

var
  Doc: TYAMLDocument;
  Pair: TYAMLPair;
  Port: TYAMLNode;
begin
  Doc := ParseYAMLFromFile('config.yaml');
  try
    WriteLn(Doc.GetString(['server', 'host']));              // localhost
    WriteLn(Doc.GetInteger(['server', 'ports', 0], 80));     // 8080
    WriteLn(Doc.GetBoolean(['server', 'tls'], False));       // FALSE (missing, so default)

    for Pair in Doc.GetMapping(['server']) do
      WriteLn(Pair.Key);                                     // host, ports
    for Port in Doc.GetSequence(['server', 'ports']) do
      WriteLn(Port.AsInteger);                               // 8080, 8081
  finally
    Doc.Free;  // frees the whole tree
  end;
end.
```

## Reading values

| Call | Returns |
| --- | --- |
| `ParseYAML(Text)`, `ParseYAMLFromFile`, `ParseYAMLFromStream` | `TYAMLDocument`; raises if the input holds more than one document |
| `ParseYAMLAll(Text)`, `...FromFile`, `...FromStream` | `TYAMLStream` of documents (`---` separated) |
| `GetString/GetInteger/GetFloat/GetBoolean(Path, Default)` | The value; `Default` when missing or null |
| `GetMapping(Path)`, `GetSequence(Path)` | The collection, or `nil` |
| `FindPath(Path)` | The node, or `nil` |
| `Node.AsString/AsInteger/AsFloat/AsBoolean/AsMapping/AsSequence` | The value; raises `EYAMLException` on a type mismatch |

- **Paths** mix keys and indexes: `['servers', 0, 'port']`. An integer step into a mapping looks up the key with that text.
- **Types follow the YAML 1.2 Core schema.** `yes`, `no`, `on` stay strings (no "Norway problem"). `"8080"` is a string: `GetInteger` raises rather than guess.
- **Integers** are `Int64`, including `0x1F` and `0o17`. **Floats** include `.inf`, `-.inf` and `.nan`; integers widen to floats.
- **Errors name the path and position**: `server.port: expected an integer, found a string at line 2, column 9`.
- **Aliases** (`*name`) point at the anchored node; nothing is copied, so "billion laughs" input stays small. Accessors follow aliases.
- **Order is kept**: mappings iterate in file order.

Options (`DefaultYAMLParseOptions`, then pass to any `Parse*` call):

| Field | Default | Meaning |
| --- | --- | --- |
| `Schema` | `ysCore` | `ysJSON` (strict JSON scalars) or `ysFailsafe` (all strings) |
| `MaxDepth` | 512 | Deepest collection nesting; 0 for no limit |
| `AllowDuplicateKeys` | `False` | Repeated mapping keys raise `EYAMLParserException` unless set |

## How it works

```mermaid
flowchart LR
    A["YAML text"] --> B["Reader → Scanner → Parser"]
    B -->|events| C["Composer → Resolver"]
    C --> D[("TYAMLNode tree")]
    D --> E["Serializer → Emitter"]
    E --> F["YAML text"]
    B -.->|"event API (streaming)"| G["Your code"]
    D <-->|"GetString, Add, for..in"| G
```

| Unit | Role | Since |
| --- | --- | --- |
| `YAML` | The only unit most programs need. Re-exports types and helpers | 0.1.0 |
| `YAML.Types` | Node classes, documents, options, positions, exceptions | 0.1.0 |
| `YAML.Reader` | Bytes → validated UTF-8: BOM, UTF-16/32 detection, rejects malformed input | 0.2.0 |
| `YAML.Scanner` | Text → tokens. Low level; the parser builds on it | 0.2.0 |
| `YAML.Parser` | Tokens → events: the streaming API. Resolves tags, checks aliases | 0.3.0 |
| `YAML.Composer` | Events → documents; anchors, duplicate keys, depth limit | 0.4.0 |
| `YAML.Resolver` | Scalar text → null, boolean, integer, float or string (Core, JSON, Failsafe) | 0.4.0 |

Full design: [docs/Roadmap.md](docs/Roadmap.md).

## Error handling

| Exception | Raised when |
| --- | --- |
| `EYAMLParserException` | Invalid YAML or malformed input bytes. `Line`, `Column` and `Reason` give the details; the message reads `mapping values are not allowed in this context at line 3, column 7` |
| `EYAMLException` | Base class. Also raised when a typed accessor meets another type |
| `EYAMLEmitterException` | A value cannot be written as YAML |

## Installation

Requirements: Free Pascal 3.2.2+, and Lazarus 4.8+ for the package and test projects.

```bash
git clone https://github.com/ikelaiah/yaml-fp.git
```

Then either:

- add `src/` to your project's unit search path (`-Fu` or *Project Options → Paths*), or
- open `packages/lazarus/yaml_fp.lpk` in Lazarus, compile it, and add it to your project's required packages.

## Testing

| Suite | Result |
| --- | --- |
| Project tests, Debug build with `heaptrc` | 94/94, 0 unfreed blocks |
| [yaml-test-suite](tests/conformance/README.md) `data-2022-01-17` | 308/308 valid (events and documents), 279/279 JSON, 94/94 invalid rejected, 0 unfreed blocks |
| Fuzzing: scanner, parser, composer and accessors (every prefix + random mutations of the corpus and suite, range checks on) | 159,800 inputs, no crashes, 0 unfreed blocks |

Build and run from the repository root (use `tests\TestRunner.exe` on Windows):

```bash
lazbuild --build-all --build-mode=Debug tests/TestRunner.lpi
```

```bash
tests/TestRunner --all --format=plain
```

Expected summary:

```text
Number of run tests: 94
Number of errors:    0
Number of failures:  0
```

Run the yaml-test-suite: see [tests/conformance/README.md](tests/conformance/README.md).

Fuzz the scanner, parser and composer (use `tests\fuzz\FuzzParser.exe` on Windows; the suite argument is optional):

```bash
fpc -MObjFPC -Sh -Cr -Co -Ci -gh -Fusrc -FUtests/fuzz/lib -FEtests/fuzz tests/fuzz/FuzzParser.lpr
tests/fuzz/FuzzParser tests/conformance/yaml-test-suite
```

Coverage details: [docs/Test-Coverage-Overview.md](docs/Test-Coverage-Overview.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). In short: branch from `main`, add a test for every fix or feature, keep CI green.

## License

MIT — see [LICENSE.md](LICENSE.md).
