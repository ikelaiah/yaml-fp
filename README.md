# yaml-fp

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Free Pascal](https://img.shields.io/badge/Free%20Pascal-3.2.2-blue.svg)](https://www.freepascal.org/)
[![Lazarus](https://img.shields.io/badge/Lazarus-4.8-orange.svg)](https://www.lazarus-ide.org/)
[![YAML](https://img.shields.io/badge/YAML-1.2.2-green.svg)](https://yaml.org/spec/1.2.2/)
[![yaml-test-suite](https://img.shields.io/badge/yaml--test--suite-402%2F402-brightgreen.svg)](tests/conformance/README.md)
[![CI](https://github.com/ikelaiah/yaml-fp/actions/workflows/ci.yml/badge.svg)](https://github.com/ikelaiah/yaml-fp/actions/workflows/ci.yml)
[![Version](https://img.shields.io/badge/Version-0.5.0-blueviolet.svg)](CHANGELOG.md)

A [YAML 1.2.2](https://yaml.org/spec/1.2.2/) parser and emitter for Free Pascal, written in plain Pascal.

> **Status: in development.** v0.5.0 reads and writes YAML. It passes every case of the official yaml-test-suite, and every valid case writes back to identical events. See the [roadmap](docs/Roadmap.md).

- **Correct:** all 402 [yaml-test-suite](https://github.com/yaml/yaml-test-suite) cases, results published below.
- **Easy:** one unit, typed lookups by path with defaults, ordered `for..in`.
- **Faithful:** key order, scalar styles, flow or block layout, anchors and tags survive a round trip.
- **No dependencies:** only the FPC RTL. No libyaml, no DLLs.

## Contents

- [Quick start](#quick-start)
- [Reading values](#reading-values)
- [Writing YAML](#writing-yaml)
- [Event API](#event-api)
- [How it works](#how-it-works)
- [Error handling](#error-handling)
- [Installation](#installation)
- [Testing](#testing)
- [Contributing](#contributing)

## Quick start

`config.yaml`:

```yaml
server:
  host: localhost
  ports: [8080, 8081]
```

Read it:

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

Change it and write it back:

```pascal
Doc.GetMapping(['server']).Add('tls', TYAMLScalar.Create('true', yskBoolean));
Doc.GetMapping(['server']).Add('motd', TYAMLScalar.Create('Hello'#10'world'#10));
SerializeYAMLToFile(Doc, 'config.yaml');
```

```yaml
server:
  host: localhost
  ports: [8080, 8081]
  tls: true
  motd: |
    Hello
    world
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

## Writing YAML

| Call | Does |
| --- | --- |
| `SerializeYAML(Doc)`, `SerializeYAML(Node)`, `SerializeYAML(Stream)` | Returns the YAML text |
| `SerializeYAMLToFile(Doc or Stream, FileName)` | Writes UTF-8; returns `False` if the file cannot be written |
| `SerializeYAMLToStream(Doc, Stream)` | Writes at the stream's current position |

- **Round trips are faithful.** Parsed documents keep key order, quoting, block or flow layout, anchors, tags and `---`/`...` markers. Comments are not kept.
- **Meaning is kept.** A string that would read back as another type is quoted: `'true'`, `'8080'`, `''`.
- **New values look hand-written.** `TYAMLScalar.Create('text')` is written plain when that is safe, quoted when needed, and as a `|` block when it holds line breaks (`#10`; a carriage return needs double quotes).
- **Long lines fold** at spaces before column 80; folding never changes the value.

Options (`DefaultYAMLEmitOptions`, then pass to any `Serialize*` call):

| Field | Default | Meaning |
| --- | --- | --- |
| `Indent` | 2 | Spaces per level, 2 to 9 |
| `LineWidth` | 80 | Fold long scalars and flow collections; 0 never folds |
| `IndentSequences` | `True` | `key:` then `  - item`; `False` puts `- item` at the key's column |
| `PreserveStyle` | `True` | Keep each node's style; `False` writes block collections and the plainest style that keeps the meaning |
| `Schema` | `ysCore` | The schema readers will use; decides which strings need quotes |

## Event API

For large inputs, or to transform YAML without a tree: events stream in and out.

```pascal
uses
  YAML.Parser, YAML.Emitter;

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

  { Reformat: tidy spacing, keep styles }
  WriteLn(EmitYAMLEvents(ParseYAMLEvents('a:   [ 1,2 ]')));  // a: [1, 2]
end.
```

Each `TYAMLEvent` carries `Kind`, `Value`, `Style`, `Anchor`, resolved `Tag`, `Flow`, and `StartMark`/`EndMark` positions. `TYAMLEmitter.Emit` takes the same events.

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
| `YAML.Serializer` | Documents → events; guards each scalar's meaning | 0.5.0 |
| `YAML.Emitter` | Events → text; style choice, indentation, line folding | 0.5.0 |

A guided tour with diagrams and a worked example: [docs/Architecture.md](docs/Architecture.md). Plan: [docs/Roadmap.md](docs/Roadmap.md).

## Error handling

| Exception | Raised when |
| --- | --- |
| `EYAMLParserException` | Invalid YAML or malformed input bytes. `Line`, `Column` and `Reason` give the details; the message reads `mapping values are not allowed in this context at line 3, column 7` |
| `EYAMLException` | Base class. Also raised when a typed accessor meets another type |
| `EYAMLEmitterException` | A tree or event stream cannot be written: invalid UTF-8, an invalid anchor name, an alias written before its anchor, events out of order |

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
| Project tests, Debug build with `heaptrc` | 115/115, 0 unfreed blocks |
| [yaml-test-suite](tests/conformance/README.md) `data-2022-01-17`: reading | 308/308 valid cases match `test.event`, 279/279 match `in.json`, 94/94 invalid cases rejected |
| yaml-test-suite: writing | 308/308 write back to identical events (from events and from node trees) with stable text; 308/308 keep their meaning with `PreserveStyle` off |
| Fuzzing: every prefix and random mutations of the corpus and suite, range checks on | 159,800 inputs: no crashes, no leaks, every parsed input writes back to identical events |

Build and run from the repository root (use `tests\TestRunner.exe` on Windows):

```bash
lazbuild --build-all --build-mode=Debug tests/TestRunner.lpi
```

```bash
tests/TestRunner --all --format=plain
```

Expected summary:

```text
Number of run tests: 115
Number of errors:    0
Number of failures:  0
```

Run the yaml-test-suite: see [tests/conformance/README.md](tests/conformance/README.md).

Fuzz reading and writing (use `tests\fuzz\FuzzParser.exe` on Windows; the suite argument is optional):

```bash
fpc -MObjFPC -Sh -Cr -Co -Ci -gh -Fusrc -FUtests/fuzz/lib -FEtests/fuzz tests/fuzz/FuzzParser.lpr
tests/fuzz/FuzzParser tests/conformance/yaml-test-suite
```

Coverage details: [docs/Test-Coverage-Overview.md](docs/Test-Coverage-Overview.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). In short: branch from `main`, add a test for every fix or feature, keep CI green.

## License

MIT — see [LICENSE.md](LICENSE.md).
