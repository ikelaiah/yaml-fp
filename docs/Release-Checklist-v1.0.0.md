# yaml-fp v1.0.0 release checklist

## Scope

- [x] M0–M5 merged to `main`: reading, writing, node tree, JSON bridge, builders, event API.
- [x] README sections: logo, How it works with a class diagram, Output format, Memory management, API reference, YAML 1.2 notes.
- [x] Header comments on every public routine and property.
- [x] Release notes `docs/Release-Notes-v1.0.0.md`.
- [x] Version 1.0.0 in the package, `YAMLFPVersion`, the README badge, the changelog, the coverage overview and the conformance baseline.

## Local gate

- [x] Build the Lazarus package from scratch.
- [x] Build and run all 137 Debug tests; confirm no errors, failures or heap leaks.
- [x] Build and run all 137 Release tests.
- [x] Build and run all seven projects under `examples/`.
- [x] Run the yaml-test-suite with `heaptrc`: 308/308 valid, 94/94 invalid, 279/279 JSON, no unexpected failures, no leaks.
- [x] Run the fuzzer on the suite: no crashes, no leaks.
- [x] Run `bash scripts/check-release-metadata.sh`.
- [x] Run `git diff --check`.

## GitHub gate

- [x] Push `feature/m6-release` and open [PR #3](https://github.com/ikelaiah/yaml-fp/pull/3).
- [x] Linux, Windows, metadata, and experimental macOS jobs passed on the [reviewed PR head](https://github.com/ikelaiah/yaml-fp/actions/runs/48655608102).
- [x] [PR #3 merged](https://github.com/ikelaiah/yaml-fp/pull/3).

## Publish

- [x] Create annotated tag `v1.0.0` on the merge commit in `main`. [Tag workflow](https://github.com/ikelaiah/yaml-fp/actions/runs/48657799700)
- [x] Check the tagged archive for source and package files and compiled output. The included example built and ran from a clean extraction.
- [x] Verify that the tag workflow published the [v1.0.0 release notes](https://github.com/ikelaiah/yaml-fp/releases/tag/v1.0.0).
