program BuildAndSaveYAML;

{ Builds a document in code, writes it, and reads it back.

  Strings that would read back as another type are quoted ('08544', 'true');
  multi-line text becomes a | block. Output:
    name: inventory
    version: 1.4.2
    replicas: 3
    ratio: 0.75
    enabled: true
    owner: null
    released: 2026-12-10
    tags:
      - api
      - internal
    limits:
      cpu: 500m
      memory: 256Mi
    notes: |
      First line
      Second line
    zip: '08544'
    port: 8080 }

{$mode objfpc}{$H+}

uses
  SysUtils, YAML;

var
  Doc, Copy: TYAMLDocument;
  FileName: string;
begin
  { YAMLMapping takes keys and values in turn; plain Pascal values become scalars }
  Doc := TYAMLDocument.Create(YAMLMapping([
    'name', 'inventory',
    'version', '1.4.2',
    'replicas', 3,
    'ratio', 0.75,
    'enabled', True,
    'owner', nil,
    'released', YAMLDateTime(EncodeDate(2026, 12, 10)),
    'tags', YAMLSequence(['api', 'internal']),
    'limits', YAMLMapping(['cpu', '500m', 'memory', '256Mi']),
    'notes', 'First line' + #10 + 'Second line' + #10,
    'zip', '08544']));
  try
    { Nodes can be added later too; the mapping owns what it is given }
    Doc.GetMapping([]).Add('port', YAMLInteger(8080));

    Write(SerializeYAML(Doc));

    FileName := GetTempDir + 'yaml-fp-example.yaml';
    if not SerializeYAMLToFile(Doc, FileName) then
      Halt(1);
  finally
    Doc.Free;
  end;

  { Reading the file back gives the same values and types }
  Copy := ParseYAMLFromFile(FileName);
  try
    WriteLn;
    WriteLn('read back: zip = ', Copy.GetString(['zip']), ', replicas = ', Copy.GetInteger(['replicas']),
      ', released = ', FormatDateTime('yyyy-mm-dd', Copy.GetDateTime(['released'])));
  finally
    Copy.Free;
  end;
  DeleteFile(FileName);
end.
