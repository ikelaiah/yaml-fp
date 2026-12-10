# yaml-fp v1.0.0

## Release date

2026-12-11

## Highlights

The first release: a YAML 1.2.2 parser and emitter for Free Pascal, in plain Pascal with no DLLs. It passes all 402 cases of the official yaml-test-suite, and every valid case writes back to identical events.

```pascal
Doc := ParseYAMLFromFile('config.yaml');
try
  Port := Doc.GetInteger(['server', 'port'], 8080);
  Doc.GetMapping(['server']).Add('tls', YAMLBoolean(True));
  SerializeYAMLToFile(Doc, 'config.yaml');
finally
  Doc.Free;
end;
```

## Included

- **Reading:** `ParseYAML`, `ParseYAMLAll` (multi-document), from text, files or streams. UTF-8, UTF-16 and UTF-32, with or without a BOM.
- **Lookups:** typed by path with defaults (`GetString`, `GetInteger`, `GetFloat`, `GetBoolean`, `GetDateTime`), `TryGet…` that never raise, ordered `for..in`, merge keys, aliases.
- **Writing:** `SerializeYAML` keeps key order, quoting, flow or block layout, anchors, tags and directives. New values are quoted only when needed.
- **Building:** `YAMLMapping([...])` and `YAMLSequence([...])` from Pascal values, plus one builder per scalar type.
- **JSON:** `YAML.JSON` converts both ways through fcl-json.
- **Event API:** `TYAMLParser.Next` reads events from buffered input. `TYAMLEmitter` buffers one document's events and accumulates the resulting YAML text.
- **Errors:** line, column and a source snippet with a caret.
- **Parse safeguards:** nesting-depth and JSON alias-expansion limits are enabled by default. Duplicate keys raise by default. Set `MaxInputBytes` to enable the input-size limit.

## Tests

- Project suite: 137 tests, no errors, failures or Debug heap leaks.
- yaml-test-suite `data-2022-01-17`: 308/308 valid cases, 94/94 invalid cases rejected, 279/279 `in.json` files matched (also through `YAMLToJSON`), 308/308 round trips, 295/295 reference outputs.
- Fuzzing: 159,800 inputs with range checks on. No crashes or leaks, and every parsed input writes back to identical events.

## Performance

On 10 MB of generated Kubernetes-style manifests (FPC 3.2.2 `-O3`, x86-64): read events 8.6 MB/s, read a tree 5.3 MB/s, write a tree 9.6 MB/s, write JSON 11.8 MB/s.

## Compatibility

- Free Pascal 3.2.2 or later; Lazarus 4.8 or later for the package and test projects.
- CI runs on Linux and Windows. macOS runs the project tests as an experimental job.
- YAML 1.2.2 Core schema. `yes`, `no` and `on` are strings. There is no YAML 1.1 mode.
- Comments are not kept when a document is written back.
- First tagged release. v0.1.0 to v0.6.0 were development milestones and were never tagged.
