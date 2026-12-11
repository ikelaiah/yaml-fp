# API reference

Use `YAML` for the document tree, typed lookups, builders, and serialization. The optional `YAML.JSON` unit converts between YAML and JSON. For event processing, use `YAML.Parser` and `YAML.Emitter`. [Function signatures](https://github.com/ikelaiah/yaml-fp/blob/v1.1.3/src/YAML.pas) · [Node types and methods](https://github.com/ikelaiah/yaml-fp/blob/v1.1.3/src/YAML.Types.pas)

## Input

| Source | One document → `TYAMLDocument` | All documents → `TYAMLStream` |
| --- | --- | --- |
| Text | `ParseYAML(Text)` | `ParseYAMLAll(Text)` |
| File | `ParseYAMLFromFile(FileName)` | `ParseYAMLAllFromFile(FileName)` |
| Open stream | `ParseYAMLFromStream(Source)` | `ParseYAMLAllFromStream(Source)` |

The single-document calls raise on a second document. Empty input gives a null root for one document and an empty collection for all documents. Stream input must report its size and position. The parser reads and buffers the remaining bytes from the current position to the end.

Pass parse options as the last argument. Start with `DefaultYAMLParseOptions`.

| Field | Default | Effect |
| --- | --- | --- |
| `Schema` | `ysCore` | Resolve plain scalars using YAML 1.2 Core. Alternatives are `ysJSON` and `ysFailsafe`. |
| `MaxDepth` | 512 | Limit collection nesting. Zero disables the limit. |
| `MaxInputBytes` | 0 | Limit input size in bytes. Zero allows any size. |
| `AllowDuplicateKeys` | `False` | A repeated mapping key raises a parse error by default. |
| `MergeKeys` | `True` | Lookups follow `<<` merges, with local keys taking precedence. |

## Lookups

Paths accept mapping keys and zero-based indexes, for example `['server', 'ports', 0]`. An empty path selects the current node or document root. Lookups follow aliases.

| Operation | Missing or null | Present |
| --- | --- | --- |
| `GetInteger(Path, Default)` and other typed getters | Returns the default | Returns the value or raises `EYAMLException` on an incompatible value |
| `TryGetInteger(Path, Value)` and other typed probes | Returns `False` | Returns `True` and assigns the value on success, or `False` on a conversion failure |
| `GetMapping(Path)`, `GetSequence(Path)` | Returns `nil` | Returns the collection or `nil` for another kind |
| `FindPath(Path)` | Returns `nil` for a missing path and a node for an explicit YAML null | Returns the resolved node |

The typed families are `String`, `Integer` (`Int64`), `Float` (`Double`), `Boolean`, and `DateTime`. String access returns the text of any non-null scalar. A quoted `'8080'` works with `GetString` and raises with `GetInteger`. Float access also accepts integers. Date/time access interprets a supported timestamp as UTC.

## Nodes and builders

| Type | Common operations |
| --- | --- |
| `TYAMLDocument` | `Root` and path lookups. Create one with `TYAMLDocument.Create(RootNode)`. |
| `TYAMLNode` | Inspect `Kind`, `Tag`, `Anchor`, `Line`, `Column`, or `IsNull`. Use `AsScalar`, `AsMapping`, or `AsSequence` when the kind is known. |
| `TYAMLScalar` | Inspect `Value`, `ScalarKind`, and `Style`. Build with `YAMLString`, `YAMLInteger`, `YAMLFloat`, `YAMLBoolean`, `YAMLDateTime`, or `YAMLNull`. |
| `TYAMLMapping` | `YAMLMapping(['host', 'localhost', 'port', 8080])`. Use `Find` or `Contains` for lookup. `Add` raises on a duplicate local key. Iterate key/value pairs in file order. |
| `TYAMLSequence` | `YAMLSequence([8080, 8081])`. Use `Count`, indexed access, `Add`, `Insert`, `Delete`, and `for..in`. |
| `TYAMLStream` | A collection of documents with `Count`, indexed access, `Add`, `Extract`, and `for..in`. |

## Ownership

Free the object returned by a parse call in a `finally` block. A document owns its root, a collection owns its children, and a document collection owns its documents. Lookup results are borrowed references. An alias references its target, which remains owned by its original collection or document.

Builders return caller-owned nodes. Adding a node to a collection or passing it to a document constructor transfers ownership. For example, a mapping frees the supplied value if `Add` rejects a duplicate key. Removing or deleting an entry frees it. `TYAMLStream.Extract(Index)` transfers a document to the caller. Input and output `TStream` objects remain caller-owned. [Ownership diagram](Architecture.md#the-node-tree)

## Output and buffering

| Destination | Call | Behavior |
| --- | --- | --- |
| UTF-8 text | `SerializeYAML(Node)`, `SerializeYAML(Doc)`, `SerializeYAML(Docs)` | Returns the complete YAML string. |
| File | `SerializeYAMLToFile(Doc, FileName)` or the `Docs` overload | Serializes to text, then creates or replaces the file. Check the Boolean result for file I/O failure. A failed write can leave a partial file. |
| Open stream, one document | `SerializeYAMLToStream(Doc, Dest)` | Builds the document text and writes it at the current position. |
| Open stream, document collection | `SerializeYAMLAllToStream(Docs, Dest)` | Writes each completed document. Earlier documents remain written if a later one fails. |

Saving preserves key order, anchors, tags, and supported scalar and collection styles. The writer omits comments and formats whitespace. Start with `DefaultYAMLEmitOptions` and pass the record as the last argument to a serializer.

| Field | Default | Effect |
| --- | --- | --- |
| `Indent` | 2 | Spaces per indentation level, from 2 to 9. |
| `LineWidth` | 80 | Target width for folding. Zero disables folding. |
| `IndentSequences` | `True` | Indent block sequence items under their mapping key. |
| `PreserveStyle` | `True` | Retain supported parsed styles where possible. |
| `Schema` | `ysCore` | Choose quoting for the schema the reader will use. |

For events, `TYAMLParser.Next` iterates buffered input without composing a tree. `TYAMLEmitter.Emit` buffers one document's events. Construct the emitter with `TYAMLEmitter.Create(Destination, Options)` to write each completed document to a stream.

## Errors

| Signal | Meaning |
| --- | --- |
| `EYAMLParserException` | Invalid YAML or input bytes. Read `Reason`, `Line`, `Column`, and, when available, `Snippet`. |
| `EYAMLEmitterException` | Serialization failed, for example because an alias precedes its anchor. File serialization can raise this before opening the output file. |
| `EYAMLException` | Base YAML exception. Also covers incompatible typed access and invalid builder arguments. Catch more specific YAML exceptions first. |
| `EFOpenError` | A file parse call could not open its input file. |

## JSON

| Call in `YAML.JSON` | Result |
| --- | --- |
| `YAMLToJSON(Node)`, `YAMLTextToJSON(Text)` | JSON text. Merges are applied when enabled and aliases are expanded. |
| `YAMLToJSONData(Node)` | A caller-owned FCL `TJSONData` tree. |
| `JSONToYAML(Data)` | A caller-owned YAML node. |
| `JSONTextToYAML(Text)` | YAML text from a JSON document. |

For node-to-JSON conversion, pass `DefaultYAMLJSONOptions` with any desired changes. `Indent` defaults to 2 and zero gives one-line output. `MaxAliasExpansion` defaults to 1,000,000 values. Recursive aliases, collection keys, and non-finite floats raise `EYAMLException`.
