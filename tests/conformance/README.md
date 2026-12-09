# yaml-test-suite conformance

Runs the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) event cases against `YAML.Parser`.

- Suite: tag `data-2022-01-17`, commit `6e6c296ae9c9d2d5c4134b4b64d01b29ac19ff6f`
- v0.3.0 baseline: 308/308 valid cases match `test.event`, 94/94 invalid cases rejected, no known failures

## Run

```bash
bash scripts/fetch-yaml-test-suite.sh
mkdir -p tests/conformance/lib
fpc -MObjFPC -Sh -Fusrc -FUtests/conformance/lib -FEtests/conformance tests/conformance/YAMLTestSuite.lpr
./tests/conformance/YAMLTestSuite tests/conformance/yaml-test-suite tests/conformance/known-failures.txt
```

Add `--verbose` to print input, expected and actual events for each failure.

## Rules

- A case with an `error` file passes when parsing raises `EYAMLParserException`.
- Any other case passes when the events match `test.event` exactly.
- `known-failures.txt` lists IDs allowed to fail. A listed case that passes fails the run, so the list stays exact.
- CI runs the suite on Linux and Windows.
- JSON (`in.json`) and emitter (`out.yaml`, `emit.yaml`) checks arrive with milestones M3 and M4.
