program AnchorsAndMerge;

{ Anchors (&name), aliases (*name) and merge keys (<<).

  Output:
    development: postgres://localhost/dev_db, pool 5
    test:        postgres://localhost/test_db, pool 2
    owners: alice, bob (the same node as admins: TRUE)
    the tree keeps "<<" as written: development has 2 entries
    with MergeKeys off, development.host is missing: TRUE }

{$mode objfpc}{$H+}

uses
  SysUtils, YAML;

procedure ShowDatabase(ADoc: TYAMLDocument; const AName: string);
begin
  { 'adapter' and 'host' are found through '<<: *defaults' }
  WriteLn(Format('%-12s %s://%s/%s, pool %d', [AName + ':',
    ADoc.GetString([AName, 'adapter']), ADoc.GetString([AName, 'host']),
    ADoc.GetString([AName, 'database']), ADoc.GetInteger([AName, 'pool'])]));
end;

var
  FileName, Owners: string;
  Doc: TYAMLDocument;
  Options: TYAMLParseOptions;
  Owner: TYAMLNode;
begin
  FileName := ExtractFilePath(ParamStr(0)) + 'database.yaml';
  Doc := ParseYAMLFromFile(FileName);
  try
    ShowDatabase(Doc, 'development');
    ShowDatabase(Doc, 'test');

    { An alias points at the anchored node: nothing is copied }
    Owners := '';
    for Owner in Doc.GetSequence(['owners']) do
    begin
      if Owners <> '' then
        Owners := Owners + ', ';
      Owners := Owners + Owner.AsString;
    end;
    WriteLn('owners: ', Owners, ' (the same node as admins: ',
      Doc.FindPath(['owners']) = Doc.FindPath(['admins']), ')');

    WriteLn('the tree keeps "<<" as written: development has ',
      Doc.GetMapping(['development']).Count, ' entries');
  finally
    Doc.Free;
  end;

  Options := DefaultYAMLParseOptions;
  Options.MergeKeys := False;
  Doc := ParseYAMLFromFile(FileName, Options);
  try
    WriteLn('with MergeKeys off, development.host is missing: ',
      Doc.FindPath(['development', 'host']) = nil);
  finally
    Doc.Free;
  end;
end.
