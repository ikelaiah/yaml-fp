# yaml-test-suite conformance

Runs the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) against yaml-fp, reading and writing.

- Suite: tag `data-2022-01-17`, commit `6e6c296ae9c9d2d5c4134b4b64d01b29ac19ff6f`
- v1.1.1 baseline: 308/308 valid cases pass, 279/279 `in.json` files match (composed and through `YAMLToJSON`), 308/308 round trips, 295/295 reference outputs, 94/94 invalid cases rejected, no known failures, 0 unfreed blocks

## Run

```bash
bash scripts/fetch-yaml-test-suite.sh
mkdir -p tests/conformance/lib
fpc -MObjFPC -Sh -gh -Fusrc -FUtests/conformance/lib -FEtests/conformance tests/conformance/YAMLTestSuite.lpr
./tests/conformance/YAMLTestSuite tests/conformance/yaml-test-suite tests/conformance/known-failures.txt
```

Add `--verbose` to print input, expected and actual events for each failure.

## Rules

- A case with an `error` file passes when parsing raises `EYAMLParserException`.
- Any other case passes when:
  - the events match `test.event` exactly;
  - the input composes into documents and, with `in.json`, they equal the JSON values (numbers compared by value, mapping keys by text);
  - written back with the default options, from its events and from its node tree, it re-reads to exactly the `test.event` events, and writing the result again gives the same text;
  - writing the node trees to a stream produces the same bytes as writing to text;
  - written with `PreserveStyle` off, it re-reads to documents with the same meaning (kinds, values, tags, anchors);
  - `out.yaml` and `emit.yaml`, when present, compose to documents with the same meaning;
  - with `in.json`, each document written by `YAMLToJSON` reads back to the same JSON value.
- `known-failures.txt` lists IDs allowed to fail. A listed case that passes fails the run, so the list stays exact.
- Linux and Windows CI require a dedicated `heaptrc` report with zero unfreed blocks.
