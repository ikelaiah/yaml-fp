program DockerCompose;

{ Reads a real-world compose file (merge keys, quoted ports, nested maps),
  then shows the error message for a broken one.

  Output:
    web  nginx:1.27  restart: unless-stopped
      ports: 80:80, 443:443
      after: api
    api  example/api:2.3  restart: unless-stopped
      env:   DATABASE_URL=postgres://db/app, WORKERS=4
      after: db
    db   postgres:17  restart: always
    volumes: db-data

    broken.yaml: mapping values are not allowed in this context at line 4, column 11
     4 |      ports: ["80:80"]
       |           ^ }

{$mode objfpc}{$H+}

uses
  SysUtils, YAML;

{ Joins the items of a sequence, or the key=value pairs of a mapping }
function Join(ANode: TYAMLNode): string;
var
  Item: TYAMLNode;
  Pair: TYAMLPair;
begin
  Result := '';
  if ANode is TYAMLSequence then
    for Item in TYAMLSequence(ANode) do
    begin
      if Result <> '' then
        Result := Result + ', ';
      Result := Result + Item.AsString;
    end
  else if ANode is TYAMLMapping then
    for Pair in TYAMLMapping(ANode) do
    begin
      if Result <> '' then
        Result := Result + ', ';
      Result := Result + Pair.Key + '=' + Pair.Value.AsString;
    end;
end;

const
  Broken =
    'services:' + #10 +
    '  web:' + #10 +
    '    image: nginx' + #10 +
    '     ports: ["80:80"]' + #10;

var
  Doc: TYAMLDocument;
  Service: TYAMLPair;
begin
  Doc := ParseYAMLFromFile(ExtractFilePath(ParamStr(0)) + 'compose.yaml');
  try
    for Service in Doc.GetMapping(['services']) do
    begin
      { 'restart' comes from '<<: *common' unless the service sets its own }
      WriteLn(Format('%-4s %s  restart: %s', [Service.Key, Service.Value.GetString(['image']),
        Service.Value.GetString(['restart'], 'no')]));
      if Service.Value.FindPath(['ports']) <> nil then
        WriteLn('  ports: ', Join(Service.Value.FindPath(['ports'])));
      if Service.Value.FindPath(['environment']) <> nil then
        WriteLn('  env:   ', Join(Service.Value.FindPath(['environment'])));
      if Service.Value.FindPath(['depends_on']) <> nil then
        WriteLn('  after: ', Join(Service.Value.FindPath(['depends_on'])));
    end;
    WriteLn('volumes: ', Doc.GetMapping(['volumes']).KeyText[0]);
  finally
    Doc.Free;
  end;

  { Errors give the position and a snippet with a caret }
  WriteLn;
  try
    ParseYAML(Broken).Free;
  except
    on E: EYAMLParserException do
    begin
      WriteLn('broken.yaml: ', E.Message);
      WriteLn(E.Snippet);
    end;
  end;
end.
