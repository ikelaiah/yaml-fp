# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).


### v0.1.0 - Project Scaffold (unreleased)

- Added the `YAML` facade unit with `YAMLFPVersion` and `YAMLSpecVersion`.
- Added `YAML.Types`: `TYAMLMark`, `EYAMLException`, `EYAMLParserException` (with `Line`, `Column`, `Reason`) and `EYAMLEmitterException`.
- Added the Lazarus package `packages/lazarus/yaml_fp.lpk`.
- Added the FPCUnit test runner with 4 tests.
- Added CI: Linux and Windows builds with a heaptrc leak gate, an experimental macOS job, example builds, a release-metadata check and a tag-driven release job.
- Added the roadmap, contributing guide, and issue and pull request templates.
