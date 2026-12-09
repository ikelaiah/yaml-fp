# Test Coverage Overview

yaml-fp v0.1.0 is the project scaffold.

## Project suite

The FPCUnit project contains 4 tests covering:

- version constants;
- `EYAMLParserException` message format, `Reason`, `Line`, `Column` and `Mark`;
- the exception hierarchy under `EYAMLException`.

The Debug build runs with `heaptrc`; the gate requires zero errors, zero failures and zero unfreed blocks. CI enforces the leak check on Windows, on Linux whenever heaptrc prints its report, and in the experimental macOS job.

## Official conformance suite

Planned for milestone M2: the [yaml-test-suite](https://github.com/yaml/yaml-test-suite) event, JSON and error cases, pinned to a data release.

## Repository checks

`scripts/check-release-metadata.sh` runs in CI. It checks that the package version, `YAMLFPVersion`, README badge, newest changelog entry and documented test counts agree, and that no compiled files are tracked. On a release tag it also requires the release notes.
