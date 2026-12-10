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

The composer pulls events from the parser, which pulls tokens from the scanner. The scanner works on buffered input. On the way out, the emitter buffers one document's events and accumulates the generated YAML in `Text`.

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

```yaml
name: app
ports: [80, 443]
```

**Tokens** (Scanner). Indentation becomes explicit start and end tokens:

```text
STREAM-START  BLOCK-MAPPING-START
  KEY SCALAR(name)  VALUE SCALAR(app)
  KEY SCALAR(ports) VALUE FLOW-SEQUENCE-START SCALAR(80) FLOW-ENTRY SCALAR(443) FLOW-SEQUENCE-END
BLOCK-END  STREAM-END
```

**Events** (Parser), in the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) notation that `YAMLEventsToText` prints. `:` marks a plain scalar, `[]` a flow sequence:

```text
+STR
 +DOC
  +MAP
   =VAL :name
   =VAL :app
   =VAL :ports
   +SEQ []
    =VAL :80
    =VAL :443
   -SEQ
  -MAP
 -DOC
-STR
```

**Tree** (Composer + Resolver). `80` is an integer because the Core schema says so; `app` is a string:

```text
TYAMLDocument
└─ TYAMLMapping
   ├─ "name"  → TYAMLScalar  app  (string)
   └─ "ports" → TYAMLSequence, Flow
                ├─ TYAMLScalar  80   (integer)
                └─ TYAMLScalar  443  (integer)
```

**Back to text** (Serializer + Emitter), after adding three values in code:

```pascal
Doc.Root.AsMapping.Add('debug', TYAMLScalar.Create('true', yskBoolean));
Doc.Root.AsMapping.Add('motd', TYAMLScalar.Create('Hello'#10'world'#10));
Doc.Root.AsMapping.Add('version', TYAMLScalar.Create('1.0'));
WriteLn(SerializeYAML(Doc));
```

```yaml
name: app
ports: [80, 443]
debug: true
motd: |
  Hello
  world
version: '1.0'
```

Parsed values keep their style (`[80, 443]` stays flow). New values get the tidiest style: the boolean stays plain, multi-line text becomes a literal block, and the string `1.0` is quoted so it does not read back as a float.

## The node tree

```mermaid
classDiagram
  class TYAMLNode {
    <<abstract>>
    Tag
    Anchor
    Line, Column
    AsString, AsInteger, AsFloat, AsBoolean
    GetString, GetInteger, GetFloat, GetBoolean
    FindPath
  }
  class TYAMLScalar {
    Value
    ScalarKind
    Style
  }
  class TYAMLSequence {
    Items
    Flow
  }
  class TYAMLMapping {
    Keys, Values
    Flow
  }
  class TYAMLAlias {
    Name
    Target
  }
  TYAMLNode <|-- TYAMLScalar
  TYAMLNode <|-- TYAMLSequence
  TYAMLNode <|-- TYAMLMapping
  TYAMLNode <|-- TYAMLAlias
  TYAMLStream *-- TYAMLDocument : owns
  TYAMLDocument *-- TYAMLNode : owns Root
  TYAMLSequence *-- TYAMLNode : owns items
  TYAMLMapping *-- TYAMLNode : owns keys and values
  TYAMLAlias ..> TYAMLNode : points at, not owned
```

- **Ownership:** a collection frees its children; `Doc.Free` frees the whole tree. `Add` takes ownership even when it raises.
- **Aliases** point at the anchored node. Nothing is copied, so `*a` costs one small object and cycles are safe.
- **Mappings** keep keys in file order. Keys can be any node; `Find('key')` matches scalar keys by text.
- **Position:** every parsed node keeps `Line` and `Column` for error messages.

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
