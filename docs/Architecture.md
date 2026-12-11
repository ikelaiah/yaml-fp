# How yaml-fp works

A guided tour of the code: the pipeline, one document followed through it, the node tree, and how the emitter picks styles.

## The pipeline

The reader decodes bytes, the scanner finds tokens, and the parser turns the tokens into events. The composer and resolver build a document tree. The serializer and emitter write the tree back to YAML. The optional JSON bridge converts between the tree and FCL JSON.

![Pipeline from YAML source through the parser and document tree to YAML output](assets/yaml-pipeline.svg)

| Stage | Unit | Job |
| --- | --- | --- |
| Reader | `YAML.Reader` | Detects UTF-8/16/32, checks the bytes, tracks line and column |
| Scanner | `YAML.Scanner` | Characters → tokens; tracks indentation and simple keys |
| Parser | `YAML.Parser` | Tokens → events; checks the grammar, resolves tag handles |
| Composer | `YAML.Composer` | Events → node tree; anchors, aliases, duplicate keys, depth limit |
| Resolver | `YAML.Resolver` | Scalar text → null, boolean, integer, float or string |
| Serializer | `YAML.Serializer` | Node tree → events; quotes strings that would read as another type |
| Emitter | `YAML.Emitter` | Events → text; picks styles, indents, folds long lines |
| JSON | `YAML.JSON` | Node tree ↔ `TJSONData`; optional, the only unit that needs fcl-json |

The composer pulls events from the parser, which pulls tokens from the scanner. The scanner works on buffered input. On the way out, the emitter buffers one document's events. It either accumulates YAML in `Text` or writes completed documents to a caller-owned stream.

Tokens and events are records holding strings, and copying such a record is slow in FPC. So the scanner keeps a queue of tokens and moves them in and out with `Move`/`FillChar` (slots past the tail never hold strings), and parser routines fill the caller's event in place (`var AEvent`). Routines that only need a token's kind and position use `PeekInfo`/`NextInfo`, which copy no strings.

Entry points by layer:

| Layer | Read | Write |
| --- | --- | --- |
| Node tree (`uses YAML`) | `ParseYAML`, `ParseYAMLAll` | `SerializeYAML` |
| Events (`uses YAML.Parser, YAML.Emitter`) | `TYAMLParser.Next`, `ParseYAMLEvents` | `TYAMLEmitter.Emit`, `EmitYAMLEvents` |

## One document, end to end

This is the input from the bundled Lazarus configuration example. Each stage below links to the unit that owns it and a focused test suite or case. [Run the example](Read-Write.md#run-the-lazarus-example)

```yaml
server:
  host: localhost
  ports: [8080, 8081]
```

**Tokens.** The scanner inserts block mapping tokens from indentation. Brackets and the comma supply the flow sequence tokens. [Scanner](https://github.com/ikelaiah/yaml-fp/blob/main/src/YAML.Scanner.pas) · [Scanner tests](https://github.com/ikelaiah/yaml-fp/blob/main/tests/TestCaseScanner.pas)

```text
STREAM-START
BLOCK-MAPPING-START KEY SCALAR(server) VALUE
  BLOCK-MAPPING-START
    KEY SCALAR(host)  VALUE SCALAR(localhost)
    KEY SCALAR(ports) VALUE [ SCALAR(8080) , SCALAR(8081) ]
  BLOCK-END
BLOCK-END
STREAM-END
```

**Events.** The parser turns punctuation and tokens into mapping, scalar, and sequence events. This uses the notation printed by `YAMLEventsToText`. The `[]` marker records the flow style. [Parser](https://github.com/ikelaiah/yaml-fp/blob/main/src/YAML.Parser.pas) · [Parser tests](https://github.com/ikelaiah/yaml-fp/blob/main/tests/TestCaseParser.pas)

```text
+STR
 +DOC
  +MAP
   =VAL :server
   +MAP
    =VAL :host
    =VAL :localhost
    =VAL :ports
    +SEQ []
     =VAL :8080
     =VAL :8081
    -SEQ
   -MAP
  -MAP
 -DOC
-STR
```

**Nodes.** The composer builds the nested mapping and sequence. The Core resolver marks `8080` and `8081` as integers and `localhost` as a string. [Composer](https://github.com/ikelaiah/yaml-fp/blob/main/src/YAML.Composer.pas) · [Resolver](https://github.com/ikelaiah/yaml-fp/blob/main/src/YAML.Resolver.pas) · [Composer tests](https://github.com/ikelaiah/yaml-fp/blob/main/tests/TestCaseComposer.pas)

```text
TYAMLDocument
└─ mapping
   └─ "server" → mapping
      ├─ "host"  → string "localhost"
      └─ "ports" → flow sequence
         ├─ integer 8080
         └─ integer 8081
```

**Output.** The example appends three values under `server`. The serializer walks the updated tree, and the emitter keeps the flow ports, quotes the numeric-looking string, and writes the message as a literal block. [Example source](https://github.com/ikelaiah/yaml-fp/blob/main/examples/BasicParseYAML/BasicParseYAML.lpr) · [Serializer](https://github.com/ikelaiah/yaml-fp/blob/main/src/YAML.Serializer.pas) · [Emitter tests](https://github.com/ikelaiah/yaml-fp/blob/main/tests/TestCaseEmitter.pas)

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

## The node tree

![A stream owns its documents and each document owns its root. An alias points to an anchored node, whose owner frees it.](assets/yaml-ownership.svg)

A document frees its root. Mappings free their keys and values, and sequences free their items. A mapping can own both an anchored node and an alias that references it. The alias stores a reference and leaves freeing the target to its owner. Collection `Add` takes ownership of the nodes passed to it, including on error. [Ownership API](API-Reference.md#ownership) · [Node types](https://github.com/ikelaiah/yaml-fp/blob/main/src/YAML.Types.pas)

## How the emitter picks a style

Every scalar goes through `ChooseStyle` in `YAML.Emitter`.

1. With `PreserveStyle` enabled, start with the scalar's recorded style.
2. When the emitter can choose freely, prefer a plain scalar if it reads back with the same meaning. Choose a literal block for suitable multiline values, single quotes when plain text would change the meaning, and double quotes when characters need escapes.
3. Check whether the style fits the position. For example, a block scalar inside a flow collection needs double quotes instead.

`AnalyzeScalar` gathers the facts used in that check, including indicator characters, surrounding whitespace, line breaks, and tabs.

Layout rules:

- **Indentation:** one `Indent` (default 2) per level. Items under `- ` start two columns after the dash.
- **Compact forms:** `- key: value` and `- - item` share the dash line.
- **Simple keys** are written on one line. A key that cannot be (a block collection, over 1024 characters, a block scalar) uses `? key` / `: value`.
- **Folding:** plain, quoted and folded scalars break at a space before passing `LineWidth`; flow collections break after a comma. Folding never changes the value.
- **Document markers:** `---` is written when needed (after directives, between documents, for an empty document) or when the document had it.

## Reading the code

| Unit | Lines | Start at | What it shows |
| --- | --- | --- | --- |
| `YAML.pas` | ~430 | the interface | The whole public API on one screen |
| `YAML.Types.pas` | ~2000 | `TYAMLNode` | Node classes, path lookups, merge keys, builders, ownership |
| `YAML.Reader.pas` | ~360 | `DecodeYAMLInput` | Encoding detection and UTF-8 validation |
| `YAML.Scanner.pas` | ~1700 | `FetchNextToken` | Indentation stack, simple keys, scalar scanning, the token queue |
| `YAML.Parser.pas` | ~1000 | `ParseNext` | A state machine, one routine per grammar rule |
| `YAML.Composer.pas` | ~470 | `TComposer.Compose` | Building a tree without recursion |
| `YAML.Resolver.pas` | ~590 | `ResolveYAMLScalar` | The Core, JSON and Failsafe schemas; floats and timestamps as text |
| `YAML.Serializer.pas` | ~350 | `WriteScalar` | Keeping a scalar's meaning on the way out |
| `YAML.Emitter.pas` | ~1400 | `ChooseStyle`, `WriteNode` | Style choice and layout |
| `YAML.JSON.pas` | ~630 | `TConverter` | Merge keys, alias limits and keys on the way to JSON |

## How it is tested

| Layer | What it proves |
| --- | --- |
| Unit tests | Each feature and error message, leak-free under heaptrc. [Test sources](https://github.com/ikelaiah/yaml-fp/tree/main/tests) |
| yaml-test-suite | The pinned valid cases match the expected events and JSON and round-trip as expected. The pinned invalid cases are rejected. [Conformance guide](https://github.com/ikelaiah/yaml-fp/blob/main/tests/conformance/README.md) |
| Fuzzer | Exercises random and truncated inputs, round trips, and the JSON bridge. [Fuzzer source](https://github.com/ikelaiah/yaml-fp/blob/main/tests/fuzz/FuzzParser.lpr) |

Coverage details: [Test-Coverage-Overview.md](Test-Coverage-Overview.md).
