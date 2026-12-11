# YAML for Free Pascal

Read a configuration value with one unit, `YAML`, and a path of keys or indexes.

## Quick start

With Free Pascal 3.2.2 or later, save this as `FirstConfig.pas` beside the `src` folder in your yaml-fp checkout or unpacked [v1.1.3 source archive](https://github.com/ikelaiah/yaml-fp/releases/tag/v1.1.3).

```pascal
program FirstConfig;
{$mode objfpc}{$H+}
uses YAML;

var Doc: TYAMLDocument;
begin
  Doc := ParseYAML('server: {port: 8080}');
  try
    WriteLn(Doc.GetInteger(['server', 'port'], 80));
  finally
    Doc.Free;
  end;
end.
```

Compile with `fpc -Fu./src FirstConfig.pas`. Run `./FirstConfig` on Linux or macOS, or `.\FirstConfig.exe` on Windows. It prints `8080`.

Try changing `8080` to `9000` and recompiling. Then try `server: {}` to see the default, `80`.

Ready to read from a file? [Run the Lazarus example](Read-Write.md#run-the-lazarus-example).

## Where to go next

- Find lookup rules, ownership, save behavior, and stream buffering. [API reference](API-Reference.md)
- Learn how bytes become tokens, events, nodes, and readable YAML. [Architecture guide](Architecture.md)
- Look up parsing, writing, error handling, and the optional JSON bridge. [Read and write YAML](Read-Write.md)
- Choose a library for your workflow. [Compare Pascal libraries](Library-Comparison.md)
- Read the pinned conformance counts and the coverage behind them. [Test coverage](Test-Coverage-Overview.md)
- See what shipped in v1.1.3 and what is planned. [Release notes](Release-Notes-v1.1.3.md) · [Roadmap](Roadmap.md)
