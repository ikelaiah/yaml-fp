# Contributing to yaml-fp

## Code style

- `{$mode objfpc}{$H+}{$J-}` in every unit.
- Pascal case for types (`TYAMLNode`), `A` prefix for parameters (`AValue`), `F` prefix for fields.
- Every public routine gets a header comment with `@param`, `@returns`, `@raises` and `@note` where they apply.
- Only the FPC RTL and `rtl-generics` in `src/`. No external libraries.
- Follow the existing formatting.

## Development setup

1. Install Free Pascal 3.2.2 or later.
2. Install Lazarus 4.8 or later.
3. Clone the repository and run the tests.

## Testing

- Add a test for every fix or feature, in `tests/TestCase*.pas`.
- Run both build modes clean:
  - `lazbuild --build-all --build-mode=Debug tests/TestRunner.lpi`, then `tests/TestRunner --all --format=plain`. Expect 0 errors, 0 failures and `0 unfreed memory blocks`.
  - `lazbuild --build-all --build-mode=Release tests/TestRunner.lpi`, then run it again.
- Run `bash scripts/check-release-metadata.sh` after changing versions, test counts or release documents. CI runs it too.
- Keep the yaml-test-suite gate green: see `tests/conformance/README.md`.
- Releases follow `docs/Release-Checklist-vX.Y.Z.md`.

### Follow a failing example

Build `examples/BasicParseYAML/BasicParseYAML.lpi` and run the example with `examples/BasicParseYAML/invalid.yaml` as its argument. The error points at the second `host` key. The scanner and parser accept the token and event sequences. The composer checks keys while inserting values into the mapping. [Duplicate-key check](src/YAML.Composer.pas) · [Composer tests](tests/TestCaseComposer.pas)

Build the Debug test runner and run the composer suite from the repository root. Use `tests\TestRunner.exe` on Windows.

```sh
lazbuild --build-all --build-mode=Debug tests/TestRunner.lpi
./tests/TestRunner --suite=TYAMLComposerTestCase --format=plain
```

After changing code, run both project build modes. Use conformance for event and output compatibility, the fuzz runner for malformed inputs and round trips, and the examples for the public API. The CI workflow lists the commands and the required leak reports. [Coverage](docs/Test-Coverage-Overview.md) · [CI workflow](.github/workflows/ci.yml)

## Build the documentation

Install [DocSprout 1.21.3](https://github.com/ikelaiah/docsprout/releases/tag/v1.21.3), formerly DocKit, with Python 3.10 or later. Run these commands from the repository root.

```sh
python -m pip install "https://github.com/ikelaiah/docsprout/archive/refs/tags/v1.21.3.zip"
docsprout audit --strict
docsprout build
```

Open `build/docs-site/index.html` for the static pages or run `docsprout serve` for local search. Edit the source Markdown under `docs/` and the page order in `docs/layout.json`.

GitHub Pages builds the published site from release tags. Update `docs/versions.json` when preparing a release. After creating the release tag, run `docsprout check-release` and `docsprout build-all` before pushing it.

## Commit messages

`<type>(<scope>):<short-description>`, lowercase, imperative, no trailing period. Types: feat, fix, docs, style, refactor, perf, test, build, ci, chore, revert. Example: `feat(scanner):add block scalar tokens`.

## Pull requests

1. Fork the repository and branch from `main`.
2. Add or update tests and documentation.
3. Open a pull request with a clear description.

## Reporting issues

Use the issue templates. Include the FPC and Lazarus versions, a minimal YAML input and the expected result.

## License

Contributions are licensed under the MIT License.
