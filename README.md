# yaml-fp

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Free Pascal](https://img.shields.io/badge/Free%20Pascal-3.2.2-blue.svg)](https://www.freepascal.org/)
[![Lazarus](https://img.shields.io/badge/Lazarus-4.8-orange.svg)](https://www.lazarus-ide.org/)
[![YAML](https://img.shields.io/badge/YAML-1.2.2-green.svg)](https://yaml.org/spec/1.2.2/)
[![CI](https://github.com/ikelaiah/yaml-fp/actions/workflows/ci.yml/badge.svg)](https://github.com/ikelaiah/yaml-fp/actions/workflows/ci.yml)
[![Version](https://img.shields.io/badge/Version-0.1.0-blueviolet.svg)](CHANGELOG.md)

A [YAML 1.2.2](https://yaml.org/spec/1.2.2/) parser and emitter for Free Pascal, written in plain Pascal.

> **Status: in development.** v0.1.0 is the project scaffold: CI, Lazarus package, test runner, shared types. Parsing and emitting arrive in later milestones. See the [roadmap](docs/Roadmap.md).

Goals for v1.0:

- **Correct:** pass the official [yaml-test-suite](https://github.com/yaml/yaml-test-suite), with results published here.
- **Easy:** one unit, typed lookups by path with defaults, ordered `for..in`.
- **Faithful:** key order, scalar styles, anchors and tags survive a parse → emit round trip.
- **No dependencies:** only the FPC RTL. No libyaml, no DLLs.

## Contents

- [Planned usage](#planned-usage)
- [How it will work](#how-it-will-work)
- [Error handling](#error-handling)
- [Installation](#installation)
- [Testing](#testing)
- [Contributing](#contributing)

## Planned usage

Target API for v1.0. Not implemented yet.

`config.yaml`:

```yaml
server:
  host: localhost
  ports: [8080, 8081]
```

```pascal
uses
  YAML;

var
  Doc: TYAMLDocument;
begin
  Doc := ParseYAMLFromFile('config.yaml');
  try
    WriteLn(Doc.GetString(['server', 'host']));              // localhost
    WriteLn(Doc.GetInteger(['server', 'ports', 0], 80));     // 8080
    WriteLn(Doc.GetBoolean(['server', 'tls'], False));       // FALSE (missing, so default)
  finally
    Doc.Free;  // frees the whole tree
  end;
end.
```

## How it will work

```mermaid
flowchart LR
    A["YAML text"] --> B["Reader → Scanner → Parser"]
    B -->|events| C["Composer → Resolver"]
    C --> D[("TYAMLNode tree")]
    D --> E["Serializer → Emitter"]
    E --> F["YAML text"]
    B -.->|"event API (streaming)"| G["Your code"]
    D <-->|"GetString, Add, for..in"| G
```

| Unit | Role | Since |
| --- | --- | --- |
| `YAML` | The only unit most programs need. Re-exports types and helpers | 0.1.0 |
| `YAML.Types` | Positions and exceptions; node classes from M3 | 0.1.0 |

Full design: [docs/Roadmap.md](docs/Roadmap.md).

## Error handling

| Exception | Raised when |
| --- | --- |
| `EYAMLParserException` | Invalid YAML. `Line`, `Column` and `Reason` give the details; the message reads `mapping values are not allowed here at line 3, column 7` |
| `EYAMLException` | Base class. Also raised when a typed accessor meets another type |
| `EYAMLEmitterException` | A value cannot be written as YAML |

## Installation

Requirements: Free Pascal 3.2.2+, and Lazarus 4.8+ for the package and test projects.

```bash
git clone https://github.com/ikelaiah/yaml-fp.git
```

Then either:

- add `src/` to your project's unit search path (`-Fu` or *Project Options → Paths*), or
- open `packages/lazarus/yaml_fp.lpk` in Lazarus, compile it, and add it to your project's required packages.

## Testing

| Suite | Result |
| --- | --- |
| Project tests, Debug build with `heaptrc` | 4/4, 0 unfreed blocks |
| yaml-test-suite | From milestone M2 |

Build and run from the repository root (use `tests\TestRunner.exe` on Windows):

```bash
lazbuild --build-all --build-mode=Debug tests/TestRunner.lpi
```

```bash
tests/TestRunner --all --format=plain
```

Expected summary:

```text
Number of run tests: 4
Number of errors:    0
Number of failures:  0
```

Coverage details: [docs/Test-Coverage-Overview.md](docs/Test-Coverage-Overview.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). In short: branch from `main`, add a test for every fix or feature, keep CI green.

## License

MIT — see [LICENSE.md](LICENSE.md).
