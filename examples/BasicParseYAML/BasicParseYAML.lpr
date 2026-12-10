program BasicParseYAML;

{ Reads a service configuration and prints the updated YAML.
  Pass a file path to use it instead of the bundled config.yaml. }

{$mode objfpc}{$H+}

uses
  SysUtils, YAML;

var
  FileName: string;
  Doc: TYAMLDocument;
  Server: TYAMLMapping;
  Host: string;
  Port: Int64;
begin
  if ParamCount = 0 then
    FileName := ExtractFilePath(ParamStr(0)) + 'config.yaml'
  else
    FileName := ParamStr(1);
  try
    Doc := ParseYAMLFromFile(FileName);
    try
      Host := Doc.GetString(['server', 'host'], 'localhost');
      Port := Doc.GetInteger(['server', 'ports', 0], 8080);
      Server := Doc.GetMapping(['server']);
      Server.Add('url', YAMLString(Format('https://%s:%d', [Host, Port])));
      Server.Add('release', YAMLString('2026'));
      Server.Add('message', YAMLString('Hello'#10'world'#10));
      Write(SerializeYAML(Doc));
    finally
      Doc.Free;
    end;
  except
    on E: EYAMLParserException do
    begin
      WriteLn(StdErr, E.Message);
      if E.Snippet <> '' then
        WriteLn(StdErr, E.Snippet);
      ExitCode := 1;
    end;
    on E: EYAMLException do
    begin
      WriteLn(StdErr, E.Message);
      ExitCode := 1;
    end;
  end;
end.
