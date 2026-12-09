# yaml-test-suite conformance

Runs the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) against `YAML.Parser` and `YAML.Composer`.

- Suite: tag `data-2022-01-17`, commit `6e6c296ae9c9d2d5c4134b4b64d01b29ac19ff6f`
- v0.4.0 baseline: 308/308 valid cases pass, 279/279 `in.json` files match, 94/94 invalid cases rejected, no known failures, 0 unfreed blocks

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
- Any other case passes when the events match `test.event` exactly, the input composes into documents, and, with `in.json`, the documents equal the JSON values (numbers compared by value, mapping keys by text).
- `known-failures.txt` lists IDs allowed to fail. A listed case that passes fails the run, so the list stays exact.
- CI runs the suite on Linux and Windows with heaptrc and requires 0 unfreed blocks.
- Emitter checks (`out.yaml`, `emit.yaml`) arrive with milestone M4.
