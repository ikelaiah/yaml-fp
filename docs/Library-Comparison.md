# How yaml-fp compares

yaml-fp is built for **editing and writing YAML on stable Free Pascal**. Its core is pure Pascal. The public API pairs typed path lookups with an editable YAML tree, so a program can change configuration values and retain key order, anchors, tags, and supported scalar and collection styles. The optional JSON bridge uses FCL JSON. [Quick start](index.md#quick-start) · [Architecture](Architecture.md)

## Free Pascal and Lazarus

| Library | What it offers | Which workflow it serves |
| --- | --- | --- |
| yaml-fp | A YAML 1.2.2 parser and emitter for FPC 3.2.2+, a Lazarus package, typed paths such as `GetInteger(['server', 'ports', 0], 8080)`, and an optional two-way JSON bridge | Read, edit, and emit YAML while keeping YAML-specific structure in the document tree. [Architecture](Architecture.md) |
| FPC `fcl-yaml` | The FPC project's YAML parser, document types, and conversion to `TJSONData`. It is documented in the daily FPC package reference and is absent from the stock FPC 3.2.2 installation | Read YAML into the FPC ecosystem, including OpenAPI, when your toolchain includes the package. [FPC package reference](https://www.freepascal.org/daily/packages/fcl-yaml/index.html) · [FPC release downloads](https://www.freepascal.org/download.html) · [OpenAPI example](https://www.freepascal.org/~michael/articles/openapi2/openapi2.pdf#page=6) |
| YamlPuller | A YAML 1.2 pull parser with `Next` and an FCL JSON conversion API. It can convert a selected subtree as it reads events and ships a Lazarus package | Consume events or extract part of a YAML file as JSON. yaml-fp adds an editable YAML tree and a YAML writer. [YamlPuller API](https://github.com/lscoughlin/YamlPuller#tyamlpuller) |
| Yaml.Json.Parser.pas | A pure Object Pascal YAML and JSON parser and serializer for Lazarus and Delphi. The build requires parts of Synapse | Use the same library across the two Pascal toolchains. yaml-fp's core uses the FPC RTL without Synapse. [Upstream README](https://github.com/biot2/Yaml.Json.Parser.pas#readme) |
| YAMLStar Pascal binding | A YAML 1.2 loader for FPC that returns FCL JSON and uses the separately installed `libyamlstar` shared library | Load YAML into a JSON-shaped model when a native shared library is acceptable. [YAMLStar bindings](https://yamlstar.org/bindings/#delphi-pascal) |

## Delphi alternatives

| Library | What it offers |
| --- | --- |
| VSoft.YAML | Delphi XE2+ parser and emitter with reference-counted interfaces, JSONPath queries, bidirectional JSON conversion, and documented comment preservation. Its selective YAML 1.1 compatibility treats `yes`, `no`, `on`, and `off` as booleans. [VSoft.YAML README](https://github.com/VSoftTechnologies/VSoft.YAML#readme) |
| Neslib.Yaml | Delphi parser, emitter, and document API built on C libyaml. Most documented targets link libyaml into the executable. The documented 32-bit macOS target uses a separate dynamic library. [Neslib.Yaml installation](https://github.com/neslib/Neslib.Yaml#installation-and-dependencies) · [YAML library directory](https://yaml.org/libraries/#delphi--free-pascal) |

## What to verify for an edit-and-write workflow

- **Scalar meaning.** yaml-fp defaults to YAML 1.2 Core, where plain `on` is a string. Choose a library with the legacy schema behavior your files require.
- **Formatting.** yaml-fp preserves supported styles and YAML structure while reformatting whitespace and discarding comments. For a comment-heavy config, test the intended edit on a representative file before choosing a library.
- **Memory.** `TYAMLParser` iterates events from buffered input. Starting with v1.1.0, `SerializeYAMLAllToStream` writes completed documents to the destination without keeping the whole output in memory.
- **Evidence.** yaml-fp publishes its results against the pinned `data-2022-01-17` yaml-test-suite corpus. The comparison uses upstream documentation and project results. It does not rank installations, benchmark other libraries, or run their conformance suites. [Test coverage](Test-Coverage-Overview.md)
