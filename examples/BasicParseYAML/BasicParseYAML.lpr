program BasicParseYAML;

{ Reads config.yaml: typed lookups by path, defaults, and iteration in file order.

  Output:
    inventory 1.4.2 (debug: off)
    listening on 0.0.0.0:8080, timeout 2.5 s, 3 retries
    server settings:
      host = 0.0.0.0
      port = 8080
      timeout = 2.5
    databases:
      primary  postgres://db1/inventory
      replica  postgres://db2/inventory (read-only) }

{$mode objfpc}{$H+}

uses
  SysUtils, YAML;

var
  Doc: TYAMLDocument;
  Pair: TYAMLPair;
  Database: TYAMLNode;
  Line: string;
begin
  Doc := ParseYAMLFromFile(ExtractFilePath(ParamStr(0)) + 'config.yaml');
  try
    { A path mixes keys and indexes; each Get... checks the type }
    WriteLn(Doc.GetString(['app', 'name']), ' ', Doc.GetString(['app', 'version']),
      ' (debug: ', BoolToStr(Doc.GetBoolean(['app', 'debug']), 'on', 'off'), ')');

    { The second argument is the default for a missing or null value }
    WriteLn('listening on ', Doc.GetString(['server', 'host']), ':', Doc.GetInteger(['server', 'port']),
      ', timeout ', Doc.GetFloat(['server', 'timeout']):0:1, ' s',
      ', ', Doc.GetInteger(['server', 'retries'], 3), ' retries');

    { Mappings iterate in file order }
    WriteLn('server settings:');
    for Pair in Doc.GetMapping(['server']) do
      WriteLn('  ', Pair.Key, ' = ', Pair.Value.AsString);

    { Lookups work on any node, so each item can be read with short paths }
    WriteLn('databases:');
    for Database in Doc.GetSequence(['databases']) do
    begin
      Line := Format('  %-8s %s', [Database.GetString(['name']), Database.GetString(['url'])]);
      if Database.GetBoolean(['readonly'], False) then
        Line := Line + ' (read-only)';
      WriteLn(Line);
    end;
  finally
    Doc.Free;  // frees the whole tree
  end;
end.
