<p align="center">
  <img src="docs/assets/yaml-fp-logo.svg" alt="yaml-fp — YAML 1.2.2 for Free Pascal" width="820">
</p>

# yaml-fp

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Free Pascal](https://img.shields.io/badge/Free%20Pascal-3.2.2-blue.svg)](https://www.freepascal.org/)
[![Lazarus](https://img.shields.io/badge/Lazarus-4.8-orange.svg)](https://www.lazarus-ide.org/)
[![YAML](https://img.shields.io/badge/YAML-1.2.2-green.svg)](https://yaml.org/spec/1.2.2/)
[![yaml-test-suite](https://img.shields.io/badge/yaml--test--suite-402%2F402-brightgreen.svg)](tests/conformance/README.md)
[![CI](https://github.com/ikelaiah/yaml-fp/actions/workflows/ci.yml/badge.svg)](https://github.com/ikelaiah/yaml-fp/actions/workflows/ci.yml)
[![Version](https://img.shields.io/badge/Version-1.1.2-blueviolet.svg)](CHANGELOG.md)

A [YAML 1.2.2](https://yaml.org/spec/1.2.2/) parser and emitter for Free Pascal, written in plain Pascal.

[Online documentation](https://ikelaiah.github.io/yaml-fp/) · [Compare Pascal YAML libraries](docs/Library-Comparison.md)

- **Correct:** passes all 402 cases of the official [yaml-test-suite](https://github.com/yaml/yaml-test-suite), reading and writing. [Results](#testing).
- **Easy:** one unit, typed lookups by path with defaults, one-call builders, merge keys, errors that point at the line.
- **Faithful:** key order, scalar styles, flow or block layout, anchors and tags survive a round trip.
- **Pure Pascal:** nesting limits and JSON alias expansion limits are enabled by default. Set `MaxInputBytes` to cap input size. The core library uses the FPC RTL.

## Contents

- [Quick start](#quick-start)
- [How it works](#how-it-works)
- [Reading values](#reading-values)
- [Writing YAML](#writing-yaml)
- [Output format](#output-format)
- [Memory management](#memory-management)
- [Error handling](#error-handling)
- [JSON](#json)
- [Event API](#event-api)
- [API reference](#api-reference)
- [YAML 1.2 notes](#yaml-12-notes)
- [Installation](#installation)
- [Examples](#examples)
- [Performance](#performance)
- [Testing](#testing)
- [Contributing](#contributing)

## Quick start

Install Free Pascal 3.2.2 or later and Lazarus 4.8 or later. From a checkout or an unpacked release archive, build the example at the repository root. [Installation options](#installation)

```sh
lazbuild --build-mode=Release examples/BasicParseYAML/BasicParseYAML.lpi
./examples/BasicParseYAML/BasicParseYAML
```

On Windows, run `.\examples\BasicParseYAML\BasicParseYAML.exe`. The example reads the bundled `config.yaml` next to the executable.

```yaml
server:
  host: localhost
  ports: [8080, 8081]
```

Open the example source to see the complete program. A lookup path can mix map keys and zero-based sequence indexes. The example reads the host and the first port, appends three values to the server mapping, and calls `SerializeYAML(Doc)` before freeing the document. [BasicParseYAML.lpr](examples/BasicParseYAML/BasicParseYAML.lpr)

```pascal
Host := Doc.GetString(['server', 'host'], 'localhost');
Port := Doc.GetInteger(['server', 'ports', 0], 8080);
```

The program prints this YAML.

```yaml
server:
  host: localhost
  ports: [8080, 8081]
  url: https://localhost:8080
  release: '2026'
  message: |
    Hello
    world
```

The ports keep their flow style. The emitter quotes `'2026'` to keep it a string and uses a literal block for the line breaks in `message`. To save a document to a file, use `SerializeYAMLToFile`. [Writing YAML](#writing-yaml)

Try the bundled duplicate-key fixture to see a parse error. Pass `examples/BasicParseYAML/invalid.yaml` as the first argument when you run the example. It exits with code 1 and prints the location and source line to standard error. [invalid.yaml](examples/BasicParseYAML/invalid.yaml)

```text
found duplicate mapping key "host" at line 3, column 3
 3 |   host: example.test
   |   ^
```

Follow the same input from tokens to the emitted YAML in the architecture guide. [Guided tour](docs/Architecture.md#one-document-end-to-end)

## How it works

```mermaid
flowchart TD
    Input["YAML source"] --> Reader["Reader, scanner and parser"]
    Reader -->|events| Composer["Composer and resolver"]
    Composer -->|nodes| Tree["Document tree"]
    Tree --> Writer["Serializer and emitter"]
    Writer --> Output["YAML output"]
```

The reader and scanner turn bytes into tokens, and the parser turns tokens into events. The composer builds a document tree from those events. To write YAML, the serializer walks the tree and the emitter chooses the layout. The guided tour shows each stage on the Quick start input. [Architecture and ownership](docs/Architecture.md)

## Reading values

| Call | Returns |
| --- | --- |
| `ParseYAML(Text)`, `ParseYAMLFromFile`, `ParseYAMLFromStream` | `TYAMLDocument`; raises if the input holds more than one document |
| `ParseYAMLAll(Text)`, `...FromFile`, `...FromStream` | `TYAMLStream` of documents (`---` separated) |
| `GetString/GetInteger/GetFloat/GetBoolean/GetDateTime(Path, Default)` | The value; `Default` when missing or null |
| `TryGetString/TryGetInteger/TryGetFloat/TryGetBoolean/TryGetDateTime(Path, out Value)` | `False` when missing, null or another type; never raises |
| `GetMapping(Path)`, `GetSequence(Path)` | The collection, or `nil` |
| `FindPath(Path)` | The node, or `nil` |
| `Node.AsString/AsInteger/AsFloat/AsBoolean/AsDateTime/AsMapping/AsSequence` | The value; raises `EYAMLException` on a type mismatch |

- **Paths** mix keys and indexes: `['servers', 0, 'port']`. An integer step into a mapping looks up the key with that text.
- **Types follow the YAML 1.2 Core schema.** `yes`, `no`, `on` stay strings (no "Norway problem"). `"8080"` is a string: `GetInteger` raises rather than guess.
- **Integers** are `Int64`, including `0x1F` and `0o17`. **Floats** include `.inf`, `-.inf` and `.nan`; integers widen to floats.
- **Errors name the path and position**: `server.port: expected an integer, found a string at line 2, column 9`.
- **Aliases** (`*name`) point at the anchored node; nothing is copied, so "billion laughs" input stays small. Accessors follow aliases.
- **Merge keys** (`<<: *defaults`) work in every lookup; the mapping's own keys win. The tree keeps `<<` as written, so it writes back unchanged.
- **Timestamps** (`2001-12-14`, `2001-12-14T21:59:43.10-05:00`) read with `AsDateTime` or `GetDateTime`, as UTC.
- **Order is kept**: mappings iterate in file order.

Options (`DefaultYAMLParseOptions`, then pass to any `Parse*` call):

| Field | Default | Meaning |
| --- | --- | --- |
| `Schema` | `ysCore` | `ysJSON` (strict JSON scalars) or `ysFailsafe` (all strings) |
| `MaxDepth` | 512 | Deepest collection nesting; 0 for no limit |
| `AllowDuplicateKeys` | `False` | Repeated mapping keys raise `EYAMLParserException` unless set |
| `MergeKeys` | `True` | `<<` keys merge mappings in lookups; `False` treats `<<` as a plain key |
| `MaxInputBytes` | 0 | Larger input raises before it is read; 0 for no limit |

## Writing YAML

| Call | Does |
| --- | --- |
| `SerializeYAML(Doc)`, `SerializeYAML(Node)`, `SerializeYAML(Stream)` | Returns the YAML text |
| `SerializeYAMLToFile(Doc or Stream, FileName)` | Writes UTF-8; returns `False` if the file cannot be written |
| `SerializeYAMLToStream(Doc, Stream)` | Writes at the stream's current position |
| `SerializeYAMLAllToStream(Docs, Stream)` | Writes each document as UTF-8 at the current position without accumulating the complete output |

Open a file stream and pass it to `SerializeYAMLAllToStream` when exporting multiple documents. You own the destination. Completed documents remain written if a later document fails. An I/O error can leave partial bytes from that document. [MultiDocument example](examples/MultiDocument/MultiDocument.lpr)

Options (`DefaultYAMLEmitOptions`, then pass to any `Serialize*` call):

| Field | Default | Meaning |
| --- | --- | --- |
| `Indent` | 2 | Spaces per level, 2 to 9 |
| `LineWidth` | 80 | Fold long scalars and flow collections; 0 never folds |
| `IndentSequences` | `True` | `key:` then `  - item`; `False` puts `- item` at the key's column |
| `PreserveStyle` | `True` | Keep each node's style; `False` writes block collections and the plainest style that keeps the meaning |
| `Schema` | `ysCore` | The schema readers will use; decides which strings need quotes |

### Building values

```pascal
Doc := TYAMLDocument.Create(YAMLMapping([
  'name', 'inventory',
  'replicas', 3,
  'ratio', 0.75,
  'enabled', True,
  'owner', nil,
  'tags', YAMLSequence(['api', 'internal']),
  'zip', '08544']));
Write(SerializeYAML(Doc));
```

```yaml
name: inventory
replicas: 3
ratio: 0.75
enabled: true
owner: null
tags:
  - api
  - internal
zip: '08544'
```

| Call | Builds |
| --- | --- |
| `YAMLMapping([Key, Value, ...])`, `YAMLSequence([Item, ...])` | A collection from Pascal values: strings, integers, floats, booleans, `nil` (null) or nodes |
| `YAMLString`, `YAMLInteger`, `YAMLFloat`, `YAMLBoolean`, `YAMLNull`, `YAMLDateTime` | One scalar |

- **The caller owns the result** until it is added to a collection or document. On a bad argument (odd count, duplicate key, pointer) the builder raises `EYAMLException` and frees every node it was given.

## Output format

| Input | Output |
| --- | --- |
| A parsed document | Preserves key order, scalar and collection styles, anchors, tags, document markers, and directives where possible. The emitter formats indentation and line breaks and omits comments |
| A string that reads as another type | Quoted, so the meaning survives: `'true'`, `'8080'`, `''`, `'- item'` |
| A new string | Plain when safe; a `\|` block when it holds line breaks; double quotes for other control characters (`"a\rb"`, `"bell\a"`). UTF-8 is written as is |
| A float | Shortest text that reads back exactly: `0.1`, `100.0`, `1e-05`, `.inf`, `.nan`. Never locale dependent |
| `YAMLDateTime(T)` | `2026-12-11T09:30:00Z`; `.25Z` when there are milliseconds; the date alone at midnight |
| A new collection | Block style, sequences indented under their key. `Flow := True` writes `[1, 2]` or `{a: 1}`; empty ones are `[]` and `{}` |
| A long scalar | Folded at spaces before `LineWidth` (80); the value does not change |
| A stream | Documents separated by `---` |

## Memory management

- `Parse*` calls and the builders return new objects; you own them.
- `Add`, `Insert`, `YAMLMapping`, `YAMLSequence` and `TYAMLDocument.Create(Root)` take ownership of the nodes passed in, also when they raise.
- **Free only the top object**: the stream, the document, or a node you never added. It frees everything beneath it.
- `Delete`, `Remove`, `Clear` and assigning `Root` free the old nodes. `TYAMLStream.Extract` hands a document back to you.
- An alias does not own its target. Each anchored node is owned once, where it was written.
- `YAMLToJSONData` returns fcl-json data that you free.

```pascal
Doc := ParseYAMLFromFile('config.yaml');
try
  // ...
finally
  Doc.Free;
end;
```

## Error handling

| Exception | Raised when |
| --- | --- |
| `EYAMLParserException` | Invalid YAML or malformed input bytes. `Line`, `Column` and `Reason` give the details; the message reads `mapping values are not allowed in this context at line 3, column 11`. `Snippet` shows the line |
| `EYAMLException` | Base class. Also raised when a typed accessor meets another type |
| `EYAMLEmitterException` | A tree or event stream cannot be written: invalid UTF-8, an invalid anchor name, an alias written before its anchor, events out of order |
| `EFOpenError` | `ParseYAMLFromFile` cannot open the file |

`E.Snippet` for the parser error above:

```text
 3 |   port: 80: 81
   |           ^
```

`SerializeYAMLToFile` returns `False` instead of raising when the file cannot be written. `JSONTextToYAML` raises `EYAMLException` with `invalid JSON: ...` and the position.

## JSON

`uses YAML.JSON` converts through fcl-json, which ships with FPC.

```pascal
WriteLn(YAMLTextToJSON('base: &b {retries: 3}' + LineEnding + 'job: {<<: *b, name: nightly}'));
```

```json
{
  "base": {
    "retries": 3
  },
  "job": {
    "retries": 3,
    "name": "nightly"
  }
}
```

| Call | Does |
| --- | --- |
| `YAMLToJSON(Node[, Options])`, `YAMLTextToJSON(Text)` | JSON text; merge keys applied, aliases expanded |
| `YAMLToJSONData(Node[, Options])` | A `TJSONData` tree; caller frees |
| `JSONToYAML(Data)`, `JSONTextToYAML(Text)` | A node tree, or YAML text; strings that look like other types stay strings. `JSONTextToYAML` reads strict RFC 8259 itself, with no code page conversions |

- Keys become strings; integers keep full `Int64`/`QWord` range; floats use the shortest exact text.
- `.inf`, `.nan`, collection keys and recursive aliases have no JSON form and raise `EYAMLException`.
- `TYAMLJSONOptions.MaxAliasExpansion` (default 1,000,000 values) stops alias "bombs"; `Indent` 0 writes one line.

## Event API

Use the event API to inspect or transform YAML without building a node tree. `TYAMLParser.Next` produces one event at a time from buffered input. `TYAMLEmitter` holds each document's events until its end. It accumulates the YAML in `Text` or writes completed documents to a caller-owned stream when constructed with `TYAMLEmitter.Create(Destination, Options)`.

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

## API reference

Functions are listed under [Reading values](#reading-values), [Writing YAML](#writing-yaml), [JSON](#json) and [Event API](#event-api). Every public routine has a header comment in its unit.

**`TYAMLNode`** (every node)

| Member | Description |
| --- | --- |
| `Kind`, `Tag`, `Anchor`, `Mark`, `Line`, `Column` | What the node is and where it was read |
| `FindPath(Path)` | The node at a path, or `nil`. Never an alias |
| `GetString`, `GetInteger`, `GetFloat`, `GetBoolean`, `GetDateTime` `(Path, Default)` | Typed lookup with a default |
| `TryGetString` … `TryGetDateTime` `(Path, out Value)` | Typed lookup that never raises |
| `GetMapping(Path)`, `GetSequence(Path)` | The collection, or `nil` |
| `AsString`, `AsInteger`, `AsFloat`, `AsBoolean`, `AsDateTime` | The value; raises on another type |
| `AsScalar`, `AsSequence`, `AsMapping` | The node as that class; raises otherwise |
| `IsNull`, `Resolved`, `ResolvedTag` | Null check; the node behind an alias; the tag that applies |

**`TYAMLScalar`:** `Create(Value, ScalarKind, Style)`, `Value` (the text as written), `ScalarKind` (`yskNull`, `yskBoolean`, `yskInteger`, `yskFloat`, `yskString`), `Style` (`yssAny`, `yssPlain`, `yssSingleQuoted`, `yssDoubleQuoted`, `yssLiteral`, `yssFolded`).

**`TYAMLSequence`:** `Add`, `Insert`, `Delete`, `Clear`, `Count`, `Items[i]` (default), `Flow`, `for Item in Sequence`.

**`TYAMLMapping`**

| Member | Description |
| --- | --- |
| `Add(Key, Value)` | String or node key. Takes ownership; raises on a duplicate key |
| `Find(Key)`, `Contains(Key)`, `IndexOf(Key)` | Lookups. `Find` and `Contains` follow merge keys |
| `Remove(Key)`, `Delete(i)`, `Clear` | Remove and free |
| `Count`, `Keys[i]`, `Values[i]`, `KeyText[i]` | Ordered access |
| `for Pair in Mapping` | `Pair.Key` (text), `Pair.KeyNode`, `Pair.Value`, in order |
| `Flow`, `MergeKeys` | Flow layout; merge-key lookups |
| `Append(Key, Value)` | Adds without the duplicate check, for loaders |

**`TYAMLAlias`:** `Name`, `Target`. Accessors act on the target.

**`TYAMLDocument`:** `Create(Root)`, `Root`, the lookups of `TYAMLNode`, `ExplicitStart`, `ExplicitEnd`, `VersionMajor`, `VersionMinor`, `TagDirectives`.

**`TYAMLStream`:** `Add`, `Extract`, `Count`, `Documents[i]` (default), `for Doc in Stream`.

## YAML 1.2 notes

Scalars are typed by the YAML 1.2.2 **Core schema**:

| Text | Type |
| --- | --- |
| `null`, `Null`, `NULL`, `~`, empty | null |
| `true`, `True`, `TRUE`, `false`, `False`, `FALSE` | boolean |
| `42`, `-7`, `+12`, `017` (decimal 17), `0o17`, `0x1F` | integer |
| `1.5`, `.5`, `1e3`, `.inf`, `-.Inf`, `.nan` | float |
| Anything else: `yes`, `no`, `on`, `off`, `0b101`, `1_000`, `12:30`, `2001-12-14` | string |

- **No "Norway problem."** `country: NO` is the string `NO`. YAML 1.1 booleans, `0b` and base-60 numbers are strings.
- **Explicit tags win.** `!!str 123` is a string, `!!int "42"` an integer. Other tags (`!!binary`, `!!set`, `!local`) are kept and written back; `%TAG` handles expand to full tags.
- **Timestamps** are strings in the tree; `AsDateTime` reads them on request.
- **Merge keys** (`<<`, from YAML 1.1) apply in lookups and JSON output; the tree keeps `<<` as written. The `MergeKeys` option turns them off.
- **Several documents:** `ParseYAML` rejects a second one; use `ParseYAMLAll`.
- **Versions:** `%YAML 1.1` and `1.2` documents are read with the Core schema and the directive is written back. `%YAML 2.0` raises.
- **Security:**
  - Aliases share the anchored node; nothing is copied, so "billion laughs" input stays small. JSON output, which must copy, stops at `MaxAliasExpansion`.
  - `MaxDepth` defaults to 512. Set `MaxInputBytes` to cap input size, which defaults to unlimited. Duplicate keys raise by default.
  - Input bytes are validated: malformed UTF-8, UTF-16 or UTF-32 raises with its position.

## Installation

Requirements: Free Pascal 3.2.2+, and Lazarus 4.8+ for the package and test projects.

```bash
git clone https://github.com/ikelaiah/yaml-fp.git
```

Then either:

- add `src/` to your project's unit search path (`-Fu` or *Project Options → Paths*), or
- open `packages/lazarus/yaml_fp.lpk` in Lazarus, compile it, and add it to your project's required packages.

## Examples

Each folder in [examples/](examples/) has a Lazarus project; CI builds and runs every one.

| Project | Shows |
| --- | --- |
| [BasicParseYAML](examples/BasicParseYAML/BasicParseYAML.lpr) | Read, edit, and print a config. Try a duplicate-key diagnostic |
| [BuildAndSaveYAML](examples/BuildAndSaveYAML/BuildAndSaveYAML.lpr) | Builders, writing a file, reading it back |
| [MultiDocument](examples/MultiDocument/MultiDocument.lpr) | `---` streams with `ParseYAMLAll` |
| [AnchorsAndMerge](examples/AnchorsAndMerge/AnchorsAndMerge.lpr) | `&anchor`, `*alias`, `<<` merge keys |
| [StreamingEvents](examples/StreamingEvents/StreamingEvents.lpr) | The event API on a large input, without a tree |
| [YAMLToJSON](examples/YAMLToJSON/YAMLToJSON.lpr) | The fcl-json bridge, both ways |
| [DockerCompose](examples/DockerCompose/DockerCompose.lpr) | A real compose file; an error with its snippet |

```bash
lazbuild --build-mode=Release examples/BasicParseYAML/BasicParseYAML.lpi
```

## Performance

Build the benchmark from the repository root. Each read, write, or lookup timing is the median of five passes. The output scenarios report peak FPC heap for a single run with either accumulated text or a destination that counts and discards the bytes. [Benchmark source](bench/Benchmark.lpr)

```sh
mkdir -p bench/lib
fpc -O3 -Fusrc -FUbench/lib -FEbench bench/Benchmark.lpr
./bench/Benchmark 3 manifests
./bench/Benchmark 3 single
./bench/Benchmark 3 lookup
./bench/Benchmark 3 small
./bench/Benchmark 12 output-text
./bench/Benchmark 12 output-stream
```

For a read baseline, one Windows x86-64 run on v1.0.0 with FPC 3.2.2 and `-O3` took 625 ms to read the 3 MB manifest set as trees, 484 ms to read it as one large document, and 375 ms for 10,000 reads of the small config. The 4,096-key case took 1,563 ms for 10,000 lookup hit/miss pairs. Timings varied across runs. A candidate change to duplicate-key checking showed no repeatable improvement.

On the same toolchain, writing 16 KiB scalar documents through an event emitter gave the following results. The FPC heap includes the emitter and its buffers. The caller's input and any storage used by the destination also contribute to memory use in a real program.

| YAML written | Accumulated text peak FPC heap | Direct stream peak FPC heap |
| --- | ---: | ---: |
| 2,999,183 bytes | 7,223,360 bytes | 79,040 bytes |
| 11,996,744 bytes | 28,803,840 bytes | 79,040 bytes |

## Testing

| Suite | Result |
| --- | --- |
| Project tests, Debug build with `heaptrc` | 140/140, 0 unfreed blocks |
| [yaml-test-suite](tests/conformance/README.md) `data-2022-01-17`: reading | 308/308 valid cases match `test.event`, 279/279 match `in.json`, 94/94 invalid cases rejected |
| yaml-test-suite: JSON | 279/279 `YAMLToJSON` outputs equal `in.json` |
| yaml-test-suite: writing | 308/308 write back to identical events (from events and from node trees) with stable text; 308/308 keep their meaning with `PreserveStyle` off |
| Fuzzing: every prefix and random mutations of the corpus and suite, range checks on | 159,800 inputs: no crashes, no leaks, every parsed input writes back to identical events and through JSON |

Build and run from the repository root (use `tests\TestRunner.exe` on Windows):

```bash
lazbuild --build-all --build-mode=Debug tests/TestRunner.lpi
```

```bash
tests/TestRunner --all --format=plain
```

Expected summary:

```text
Number of run tests: 140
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
