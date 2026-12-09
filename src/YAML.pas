{ YAML.pas
  The one unit most programs need: `uses YAML;`

  Status: milestone M0 (project scaffold). Parsing and emitting are not
  implemented yet; see docs/Roadmap.md.

  Follows the YAML 1.2.2 specification. Unit layout:
    YAML.Types   positions, exceptions (node classes from M3)
}
unit YAML;

{$mode objfpc}{$H+}{$J-}

interface

uses
  YAML.Types;

const
  { yaml-fp release, kept in step with packages/lazarus/yaml_fp.lpk }
  YAMLFPVersion = '0.1.0';
  { The YAML specification version yaml-fp follows }
  YAMLSpecVersion = '1.2.2';

type
  { Re-exported types }
  TYAMLMark = YAML.Types.TYAMLMark;

  { Re-exported exceptions }
  EYAMLException = YAML.Types.EYAMLException;
  EYAMLParserException = YAML.Types.EYAMLParserException;
  EYAMLEmitterException = YAML.Types.EYAMLEmitterException;

implementation

end.
