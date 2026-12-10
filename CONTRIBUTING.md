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
