# YAML for Free Pascal

Use yaml-fp when a Free Pascal application needs to read a YAML configuration, change a value, and write YAML a person can still read. One unit gives you typed path lookups and a document tree. The writer keeps key order, anchors, tags, and supported scalar and collection styles. [Compare Pascal libraries](Library-Comparison.md)

## Quick start

Install Free Pascal 3.2.2 or later and Lazarus 4.8 or later. From the repository root, build the bundled configuration example.

```sh
lazbuild --build-mode=Release examples/BasicParseYAML/BasicParseYAML.lpi
./examples/BasicParseYAML/BasicParseYAML
```

On Windows, run `.\examples\BasicParseYAML\BasicParseYAML.exe`. The example reads the configuration next to the executable, adds a URL, release label, and multiline message, and prints the updated YAML. [Example source](https://github.com/ikelaiah/yaml-fp/blob/main/examples/BasicParseYAML/BasicParseYAML.lpr) · [Input and exact output](Architecture.md#one-document-end-to-end)

## Where to go next

- Learn how bytes become tokens, events, nodes, and readable YAML. [Architecture guide](Architecture.md)
- Look up parsing, writing, error handling, and the optional JSON bridge. [Read and write YAML](Read-Write.md)
- Read the pinned conformance counts and the coverage behind them. [Test coverage](Test-Coverage-Overview.md)
- See what shipped in v1.1.1 and what is planned. [Release notes](Release-Notes-v1.1.1.md) · [Roadmap](Roadmap.md)
