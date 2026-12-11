# Read and write YAML

Add `src/` to your project's unit search path and include `YAML` in the uses clause. In Lazarus 4.8 or later, you can also compile `packages/lazarus/yaml_fp.lpk` and add it to your project's required packages.

## Run the Lazarus example

From the repository root, build the example and run it with the bundled `config.yaml`.

```sh
lazbuild --build-mode=Release examples/BasicParseYAML/BasicParseYAML.lpi
./examples/BasicParseYAML/BasicParseYAML
```

On Windows, run `.\examples\BasicParseYAML\BasicParseYAML.exe`. It prints the configuration with defaults for `url`, `release`, and `message` under `server`. Existing values take precedence. Pass a YAML file as the first argument to try your own. A missing or non-mapping `server` produces a diagnostic and exit code 1. Try `examples/BasicParseYAML/invalid.yaml` for a duplicate-key diagnostic with a source snippet. [Bundled input and output](Architecture.md#one-document-end-to-end)

## Read a config

| Operation | API |
| --- | --- |
| Read one document | `ParseYAML`, `ParseYAMLFromFile`, or `ParseYAMLFromStream` |
| Read multiple documents | `ParseYAMLAll`, `ParseYAMLAllFromFile`, or `ParseYAMLAllFromStream` |
| Read a value | `GetString`, `GetInteger`, `GetFloat`, `GetBoolean`, or `GetDateTime` with a path and a default |
| Check a value before using it | The corresponding `TryGet` method returns a Boolean and assigns an output value on success |

Paths mix mapping keys and zero-based sequence indexes. For example, `Doc.GetInteger(['server', 'ports', 0], 8080)` reads the first port and uses `8080` if the value is missing or null. A typed `Get` raises for an incompatible value. [Runnable example](Architecture.md#one-document-end-to-end)

Call `Free` on the returned document or stream when you are done. A document owns its root and collections own their children. [Ownership diagram](Architecture.md#the-node-tree)

## Write a config

Build values with helpers such as `YAMLString`, `YAMLInteger`, `YAMLMapping`, and `YAMLSequence`. When you add a node to a collection, it takes ownership.

This example writes a separate file. Saving keeps mapping order, anchors, tags, and supported styles. It omits comments and reformats whitespace. With `SysUtils` and `YAML` in the uses clause and `Doc: TYAMLDocument` declared:

```pascal
Doc := ParseYAMLFromFile('config.yaml');
try
  if not SerializeYAMLToFile(Doc, 'output.yaml') then
    raise Exception.Create('Could not write output.yaml');
finally
  Doc.Free;
end;
```

| Destination | API |
| --- | --- |
| A string | `SerializeYAML` accepts a node, document, or document stream |
| A file | `SerializeYAMLToFile` writes UTF-8 and returns a Boolean |
| An open stream | `SerializeYAMLToStream` writes a document at the current position |
| An open stream with multiple documents | `SerializeYAMLAllToStream` writes one document at a time, starting with v1.1.0 |

The stream remains caller-owned. For direct multi-document output, completed documents remain written after a later failure. An I/O error can leave part of the current document. [Output and buffering](API-Reference.md#output-and-buffering)

## Exceptions and JSON

Catch `EYAMLParserException` for malformed YAML. It exposes a reason, line, column, and a source snippet when available. Write `E.Snippet` to show the source line and caret.

Add `YAML.JSON` for the optional FCL JSON bridge. `YAMLToJSON` exports a YAML node. `JSONToYAML` converts a `TJSONData` value, and `JSONTextToYAML` reads JSON text directly. YAML values that cannot be represented in JSON, such as complex mapping keys or recursive aliases, raise `EYAMLException`. [JSON bridge reference](API-Reference.md#json)
