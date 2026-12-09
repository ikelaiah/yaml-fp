{ YAML.pas
  The one unit most programs need: `uses YAML;`

  Status: milestone M2 (reader, scanner, parser). The document tree and
  emitting are not implemented yet; see docs/Roadmap.md. For the streaming
  event API, add `uses YAML.Parser`.

  Follows the YAML 1.2.2 specification. Unit layout:
    YAML.Types     positions, scalar styles, exceptions (node classes from M3)
    YAML.Reader    bytes -> validated UTF-8 (BOM, UTF-16/32 detection)
    YAML.Scanner   text -> tokens
    YAML.Parser    tokens -> events (streaming API)
}
unit YAML;

{$mode objfpc}{$H+}{$J-}

interface

uses
  YAML.Types;

const
  { yaml-fp release, kept in step with packages/lazarus/yaml_fp.lpk }
  YAMLFPVersion = '0.3.0';
  { The YAML specification version yaml-fp follows }
  YAMLSpecVersion = '1.2.2';

type
  { Re-exported types }
  TYAMLMark = YAML.Types.TYAMLMark;
  TYAMLScalarStyle = YAML.Types.TYAMLScalarStyle;

  { Re-exported exceptions }
  EYAMLException = YAML.Types.EYAMLException;
  EYAMLParserException = YAML.Types.EYAMLParserException;
  EYAMLEmitterException = YAML.Types.EYAMLEmitterException;

implementation

end.
