program YAMLToJSON;

(* YAML <-> JSON through fcl-json (ships with FPC): uses YAML.JSON.

   Output:
     {
       "name": "app",
       "ports": [
         80,
         443
       ],
       "base": {
         "retries": 3
       },
       "job": {
         "retries": 3,
         "name": "nightly"
       }
     }
     second port from fcl-json: 443
     name: app
     tags:
       - a
       - b
     ok: true
     zip: '08544' *)

{$mode objfpc}{$H+}

uses
  SysUtils, fpjson, YAML, YAML.JSON;

const
  Source =
    'name: app' + #10 +
    'ports: [80, 443]' + #10 +
    'base: &base {retries: 3}' + #10 +
    'job: {<<: *base, name: nightly}' + #10;

var
  Doc: TYAMLDocument;
  Data: TJSONData;
begin
  { Text to text; merge keys are applied, aliases expanded }
  WriteLn(YAMLTextToJSON(Source));

  { Or hand a tree to fcl-json }
  Doc := ParseYAML(Source);
  try
    Data := YAMLToJSONData(Doc.Root);
    try
      WriteLn('second port from fcl-json: ', Data.FindPath('ports[1]').AsInteger);
    finally
      Data.Free;
    end;
  finally
    Doc.Free;
  end;

  { JSON to YAML: strings that look like other types stay strings }
  Write(JSONTextToYAML('{"name": "app", "tags": ["a", "b"], "ok": true, "zip": "08544"}'));
end.
