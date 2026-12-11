# yaml-fp roadmap

A YAML 1.2.2 parser and emitter for Free Pascal. Pure Pascal, no DLLs, toml-fp-grade docs and tests.

## Goals

- **Correct:** pass the official [yaml-test-suite](https://github.com/yaml/yaml-test-suite) (event, JSON and error cases), pinned to a release tag. Known gaps listed in `known-failures.txt`, target empty.
- **Easy:** `uses YAML;`, one call to parse, typed path lookups with defaults, ordered `for..in`.
- **Faithful:** key order, scalar styles, flow/block style, anchors and tags survive a parse → emit round trip.
- **Bounded:** depth and JSON alias expansion limits are enabled by default. Callers can set an input-size limit.
- **No dependencies:** FPC RTL + `rtl-generics` only. No libyaml. Optional JSON bridge uses `fcl-json` (ships with FPC) in a separate unit.
- **Targets:** FPC 3.2.2+, Lazarus 4.8+, Windows / Linux / macOS, `{$mode objfpc}{$H+}{$J-}`.

## Why it exists

yaml-fp gives projects on FPC 3.2.2 a pure Pascal route from parsing through editing and writing, with typed access to YAML values and published conformance results. FPC's development tree and other Pascal projects offer useful options for parsing, JSON conversion, and Delphi compatibility. [Library comparison](Library-Comparison.md)

## Architecture

Layered like libyaml/PyYAML (proven, testable per layer):

```text
bytes → Reader → Scanner → Parser ──events──► Composer → Resolver → TYAMLNode tree
                                                                        │
text  ◄── Writer ◄── Emitter ◄──events── Serializer ◄───────────────────┘
```

| Unit | Role |
| --- | --- |
| `YAML` | Facade. The only unit most programs need |
| `YAML.Types` | Node classes, enums, exceptions |
| `YAML.Reader` | UTF-8/16/32 detection (BOM + null-byte heuristic), line/column tracking |
| `YAML.Scanner` | Tokens: indentation stack, simple-key tracking, flow levels, block scalars |
| `YAML.Parser` | Tokens → events, one event at a time from buffered input |
| `YAML.Composer` | Events → node tree; anchors, aliases, tags, multi-document |
| `YAML.Resolver` | Tag resolution: Core (default), JSON, Failsafe schemas |
| `YAML.Emitter` | Events → text; style choice, quoting, line folding |
| `YAML.Serializer` | Node tree → events |
| `YAML.JSON` | Optional: `YAMLToJSON` / `JSONToYAML` via fcl-json |

The conformance harness checks the public event API through `TYAMLParser`.

## Data model

```text
TYAMLNode (abstract)      Tag, Anchor, Style, Line, Column, Kind
├─ TYAMLScalar            Value (raw text), ScalarKind: Null/Bool/Int/Float/Str
│                         AsString / AsInteger / AsFloat / AsBoolean / IsNull
├─ TYAMLSequence          Count, Items[i], Add, Insert, Delete, for..in
├─ TYAMLMapping           ordered; Count, Keys[i], Values[i], Add, Remove, Find, for..in
│                         string-key fast path + complex keys (any node)
└─ TYAMLAlias             Target (non-owning); accessors follow it transparently
TYAMLDocument             Root, directives (%YAML, %TAG), explicit start/end flags
TYAMLStream               list of documents (multi-doc files)
```

Decisions:

- **Core schema by default:** `no`/`on`/`yes` stay strings (no "Norway problem"). Optional `ysYAML11` resolver flag later.
- **Aliases are not copied.** `TYAMLAlias` points at the anchored node, so memory stays linear and cycles are impossible to free twice.
- **Merge keys (`<<`)**: off in the tree, honoured by lookups when `Options.MergeKeys` (default on: docker-compose, GitLab CI rely on it).
- **Integers:** `Int64`; out-of-range stays a string-backed scalar with `AsString`, raises on `AsInteger`.
- **Floats:** shortest round-trip, locale-independent (reuse toml-fp's float writer). `.inf`, `-.inf`, `.nan`.
- **Timestamps:** not resolved by Core schema; helper `AsDateTime` parses ISO 8601 on demand.

## Public API (facade)

```pascal
uses YAML;

Doc := ParseYAMLFromFile('config.yaml');      // TYAMLDocument, first doc
try
  Host := Doc.GetString(['server', 'host'], 'localhost');
  Port := Doc.GetInteger(['servers', 0, 'port'], 8080);   // array of const: keys + indexes
  for Pair in Doc.GetMapping(['env']) do WriteLn(Pair.Key, '=', Pair.Value.AsString);

  Doc.Root.AsMapping.Add('debug', YAMLBoolean(True));
  WriteLn(SerializeYAML(Doc));
finally
  Doc.Free;                                  // frees the whole tree
end;
```

| Function | Returns |
| --- | --- |
| `ParseYAML(Text; Options)` / `ParseYAMLFromFile` / `ParseYAMLFromStream` | A single `TYAMLDocument`. The `ParseYAMLAll` family reads multiple documents |
| `ParseYAMLAll(...)` | `TYAMLStream` |
| `SerializeYAML(Node or Doc; Options)` / `SerializeYAMLToFile` / `...ToStream` | `string` / `Boolean` / — |
| `YAMLString`, `YAMLInteger`, `YAMLFloat`, `YAMLBoolean`, `YAMLNull`, `YAMLSequence`, `YAMLMapping` | new nodes, caller owns |
| `GetString/Integer/Float/Boolean(Path; Default)`, `GetMapping/GetSequence(Path)`, `FindPath(Path)` | on document and every collection node |
| `TryGet…(Path, out V): Boolean` | no-raise variants |

`TYAMLParseOptions` controls the schema, merge keys, `MaxDepth` (512), and `MaxInputBytes` (0, unlimited). `TYAMLEmitOptions` controls indentation, line width, and style preservation. `TYAMLJSONOptions.MaxAliasExpansion` limits JSON conversion.

Errors: `EYAMLException` (base, wrong-type access) → `EYAMLParserException` (`Line`, `Column`, `Snippet` with caret: `mapping values are not allowed here at line 3, column 7`) and `EYAMLEmitterException`.

## Milestones

| # | Deliverable | Gate | Status |
| --- | --- | --- | --- |
| M0 | Repo scaffold: CI (Ubuntu, Windows, macOS), Lazarus package, FPCUnit runner, heaptrc leak gate, metadata script, issue/PR templates | Empty suite green on all OSes | Done; CI green on Linux, Windows, macOS |
| M1 | Reader + Scanner | Token tests for every production group in spec ch. 6–9 | Done (v0.2.0) |
| M2 | Parser → events; yaml-test-suite harness comparing `test.event` | 100% of valid event cases, 100% of `error` cases rejected | Done (v0.3.0): 308/308, 94/94 |
| M3 | Composer + Resolver; node tree, anchors, tags, multi-doc, path lookups | All `in.json` cases match; leak-free on full suite | Done (v0.4.0): 279/279 JSON, 0 leaks |
| M4 | Serializer + Emitter | `out.yaml`/`emit.yaml` cases; parse → emit → parse event-equal on every valid case | Done (v0.5.0): 308/308 event-equal from events and trees, 295/295 reference files |
| M5 | Usability: builders, merge keys, limits, error snippets, `YAML.JSON`, `AsDateTime`, `TryGet…`; parse speed (fill tokens and events in place) | Fuzz/limit tests; examples build in CI; benchmark in README | Done (v0.6.0): 279/279 `YAMLToJSON` outputs equal `in.json`; reading 1.7× faster than v0.5.0 |
| M6 | Docs and v1.0.0 release | Release checklist passes | [Released](https://github.com/ikelaiah/yaml-fp/releases/tag/v1.0.0), [release checklist](Release-Checklist-v1.0.0.md) |
| M7 | Runnable Quick start and guided tour | Example output and error match the docs. Diagrams explain the pipeline and ownership | v1.1.0 |
| M8 | Contributor walkthrough, leak reports, and benchmark workloads | Reproduce a focused test. Measure read, lookup, and output workloads | v1.1.0 |
| M9 | Write completed documents directly to a stream | Byte parity across conformance. Output memory tracks the largest document | v1.1.0 |

Planned for **v1.2.0**: a typed API for updating an existing value by path. The design will define how updates handle missing paths, aliases, and merge keys.

Further work includes RTTI object mapping, comment-preserving round trips, and an opt-in YAML 1.1 resolver. Keep reading and lookup optimizations tied to measured use cases.

## Testing

- **Project suite (FPCUnit):** small focused tests per layer; regression test for every bug.
- **Conformance:** `tests/conformance/` pins yaml-test-suite `data-2022-01-17` (fetched by `scripts/fetch-yaml-test-suite.sh`); runner `YAMLTestSuite.lpr` (events, errors, composition, `in.json`, round trips, reference outputs); `known-failures.txt`.
- **Round trip:** every valid suite case parse → emit → parse, events equal.
- **Leaks:** Debug build with heaptrc, 0 unfreed blocks, enforced in CI.
- **Robustness:** malformed and truncated inputs (every suite file cut at every byte) must raise, never crash or hang.
- **Benchmarks:** `bench/Benchmark.lpr` reads and writes generated Kubernetes-style manifests, MB/s in README; CI runs it on 1 MB to keep it building.

## Documentation (mirror toml-fp)

- `README.md`: logo, badges (FPC, Lazarus, YAML 1.2.2, CI, version), 4-bullet pitch, contents, Quick start (input → code → output), How it works (mermaid flow + class diagram + unit table), Reading values, Building and writing, Output format table, Memory management, Error handling table, API reference, YAML 1.2 notes (Core schema, Norway problem, merge keys, multi-doc, security limits), Installation, Testing table with suite numbers, Examples table.
- `CHANGELOG.md` (Keep a Changelog), `CONTRIBUTING.md`, `LICENSE.md` (MIT).
- `docs/Test-Coverage-Overview.md`, `docs/Release-Notes-vX.md`, `docs/Release-Checklist-vX.md`, `tests/conformance/README.md`.
- Every public routine has a `{ ... @param @returns @raises @note }` header, as in toml-fp.
- `scripts/check-release-metadata.sh` keeps version, badge, changelog and test counts in sync.

## Examples

| Project | Shows |
| --- | --- |
| `BasicParseYAML` | Path lookups, defaults, iteration |
| `BuildAndSaveYAML` | Building a tree and writing it |
| `MultiDocument` | `---` streams, `ParseYAMLAll` |
| `AnchorsAndMerge` | `&anchor`, `*alias`, `<<` |
| `StreamingEvents` | Event API on a large file |
| `YAMLToJSON` | The fcl-json bridge |
| `DockerCompose` | Reading a real-world compose file |

## Risks

| Risk | Mitigation |
| --- | --- |
| Scanner complexity (simple keys, indentation, flow in block) | Port libyaml's proven algorithm structure; test per token rule before the parser |
| Round-trip fidelity vs. simplicity | Store style/raw text on nodes; emitter uses them only when `PreserveStyle` |
| Alias graphs and ownership | Non-owning `TYAMLAlias`; anchors resolved only to earlier nodes |
| Suite edge cases (tabs, BOM mid-stream, directives) | Conformance runs from M2; gaps tracked, never hidden |
