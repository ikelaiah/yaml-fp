# How yaml-fp works

A guided tour of the code: the pipeline, one document followed through it, the node tree, and how the emitter picks styles.

## The pipeline

Reading and writing are mirror images. Each stage is one unit and does one job.

```mermaid
flowchart LR
  B([bytes]) --> R[Reader] -- UTF-8 --> S[Scanner] -- tokens --> P[Parser]
  P -- events --> C[Composer]
  C <--> V[Resolver]
  C --> T[(node tree)]
  T --> Z[Serializer] -- events --> E[Emitter] --> Y([YAML text])
  T <--> J[JSON] <--> F([fcl-json])
```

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

```mermaid
sequenceDiagram
  participant App
  participant Composer
  participant Parser
  participant Scanner
  App->>Composer: ParseYAML(text)
  loop until STREAM-END
    Composer->>Parser: Next
    Parser->>Scanner: Next / Peek
    Scanner-->>Parser: token
    Parser-->>Composer: event
  end
  Composer-->>App: TYAMLDocument
```

Tokens and events are records holding strings, and copying such a record is slow in FPC. So the scanner keeps a queue of tokens and moves them in and out with `Move`/`FillChar` (slots past the tail never hold strings), and parser routines fill the caller's event in place (`var AEvent`). Routines that only need a token's kind and position use `PeekInfo`/`NextInfo`, which copy no strings.

Entry points by layer:

| Layer | Read | Write |
| --- | --- | --- |
| Node tree (`uses YAML`) | `ParseYAML`, `ParseYAMLAll` | `SerializeYAML` |
| Events (`uses YAML.Parser, YAML.Emitter`) | `TYAMLParser.Next`, `ParseYAMLEvents` | `TYAMLEmitter.Emit`, `EmitYAMLEvents` |

## One document, end to end

This is the input from the runnable Quick start. Each stage below links to the unit that owns it and a focused test suite or case. [Quick start](../README.md#quick-start)

```yaml
server:
  host: localhost
  ports: [8080, 8081]
```

**Tokens.** The scanner inserts block mapping tokens from indentation. Brackets and the comma supply the flow sequence tokens. [Scanner](../src/YAML.Scanner.pas) · [Scanner tests](../tests/TestCaseScanner.pas)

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

**Events.** The parser turns punctuation and tokens into mapping, scalar, and sequence events. This uses the notation printed by `YAMLEventsToText`. The `[]` marker records the flow style. [Parser](../src/YAML.Parser.pas) · [Parser tests](../tests/TestCaseParser.pas)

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

**Nodes.** The composer builds the nested mapping and sequence. The Core resolver marks `8080` and `8081` as integers and `localhost` as a string. [Composer](../src/YAML.Composer.pas) · [Resolver](../src/YAML.Resolver.pas) · [Composer tests](../tests/TestCaseComposer.pas)

```text
TYAMLDocument
└─ mapping
   └─ "server" → mapping
      ├─ "host"  → string "localhost"
      └─ "ports" → flow sequence
         ├─ integer 8080
         └─ integer 8081
```

**Output.** The example appends three values under `server`. The serializer walks the updated tree, and the emitter keeps the flow ports, quotes the numeric-looking string, and writes the message as a literal block. [Example source](../examples/BasicParseYAML/BasicParseYAML.lpr) · [Serializer](../src/YAML.Serializer.pas) · [Emitter tests](../tests/TestCaseEmitter.pas)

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

```mermaid
flowchart TD
    Stream["TYAMLStream"] -->|owns documents| Doc["TYAMLDocument"]
    Doc -->|owns root| Map["TYAMLMapping"]
    Map -->|owns keys and values| Anchor["Anchored node"]
    Map -->|owns keys and values| Alias["TYAMLAlias"]
    Alias -.->|references target| Anchor
```

A document frees its root. Mappings free their keys and values, and sequences free their items. A mapping can own both an anchored node and an alias that references it. The alias stores a reference and leaves freeing the target to its owner. Collection `Add` takes ownership of the nodes passed to it, including on error. [Ownership API](../README.md#memory-management) · [Node types](../src/YAML.Types.pas)

## How the emitter picks a style

Every scalar goes through `ChooseStyle` in `YAML.Emitter`:

```mermaid
flowchart TD
  A[scalar] --> B{PreserveStyle on, and a style asked for?}
  B -- yes --> C[the asked style]
  B -- "no, or yssAny" --> D["tidiest style: tab → double-quoted,
  multi-line → literal block,
  plain if it reads back the same,
  else single-quoted"]
  C --> E{allowed where it stands?}
  D --> E
  E -- yes --> W[write it]
  E -- no --> F["nearest that fits: block → double-quoted,
  plain → literal or single-quoted,
  single-quoted → double-quoted"]
  F --> W
```

What decides "allowed": `AnalyzeScalar` reads the text once and records facts, such as an indicator at the start (`- `, `#`, `&`), `: ` or ` #` inside, white space at the ends, line breaks, and characters that need escapes. `ChooseStyle` then weighs those facts against where the scalar stands (a key, a flow collection, a block value).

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
| [Unit tests](../tests) | Each feature and error message, leak-free under heaptrc |
| [yaml-test-suite](../tests/conformance/README.md) | Every valid case reads to the expected events and JSON, writes back to identical events, and keeps its meaning with `PreserveStyle` off; every invalid case is rejected |
| [Fuzzer](../tests/fuzz/FuzzParser.lpr) | Random and truncated inputs never crash, never leak, always write back to identical events, and survive a trip through JSON |

Coverage details: [Test-Coverage-Overview.md](Test-Coverage-Overview.md).
