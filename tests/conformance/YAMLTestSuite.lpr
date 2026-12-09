program YAMLTestSuite;

{ Runs the yaml-test-suite event cases against YAML.Parser.

  Usage: YAMLTestSuite <suite-dir> [known-failures.txt] [--verbose]

  - A case with an `error` file passes when parsing raises EYAMLParserException.
  - Any other case passes when the events match `test.event` exactly.
  - IDs listed in known-failures.txt may fail; a listed case that passes is
    reported so the list stays honest.
  Exit code 0 when every unlisted case passes and no listed case passes. }

{$mode objfpc}{$H+}{$J-}

uses
  SysUtils, Classes, YAML.Types, YAML.Parser;

var
  Known, Report: TStringList;
  Verbose: Boolean;
  ValidTotal, ValidPassed, ErrorTotal, ErrorPassed: Integer;
  Unexpected, NowPassing, KnownFailing: Integer;

function ReadBytes(const AFileName: string): RawByteString;
var
  Stream: TFileStream;
begin
  Result := '';
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, Stream.Size);
    if Stream.Size > 0 then
      Stream.ReadBuffer(Result[1], Stream.Size);
  finally
    Stream.Free;
  end;
end;

function Visible(const AText: string): string;
begin
  Result := StringReplace(AText, #10, '\n', [rfReplaceAll]);
  Result := StringReplace(Result, #9, '\t', [rfReplaceAll]);
end;

function FirstDifference(const AExpected, AActual: string): string;
var
  E, A: TStringList;
  I: Integer;
begin
  E := TStringList.Create;
  A := TStringList.Create;
  try
    E.Text := AExpected;
    A.Text := AActual;
    for I := 0 to E.Count - 1 do
      if (I >= A.Count) or (E[I] <> A[I]) then
      begin
        if I < A.Count then
          Exit(Format('line %d: expected "%s", got "%s"', [I + 1, E[I], A[I]]))
        else
          Exit(Format('line %d: expected "%s", got end of events', [I + 1, E[I]]));
      end;
    if A.Count > E.Count then
      Exit(Format('line %d: unexpected "%s"', [E.Count + 1, A[E.Count]]));
    Result := 'events differ';
  finally
    E.Free;
    A.Free;
  end;
end;

procedure RunCase(const ADir, AId: string);
var
  Input: RawByteString;
  Expected, Actual, Detail: string;
  IsError, Ok: Boolean;
begin
  Input := ReadBytes(ADir + 'in.yaml');
  IsError := FileExists(ADir + 'error');
  Detail := '';
  Actual := '';
  try
    Actual := YAMLEventsToText(Input);
    if IsError then
    begin
      Ok := False;
      Detail := 'accepted invalid YAML';
    end
    else
    begin
      Expected := StringReplace(ReadBytes(ADir + 'test.event'), #13#10, #10, [rfReplaceAll]);
      Ok := Actual = Expected;
      if not Ok then
        Detail := FirstDifference(Expected, Actual);
    end;
  except
    on E: EYAMLParserException do
    begin
      Ok := IsError;
      if not Ok then
        Detail := 'rejected: ' + E.Message;
    end;
    on E: Exception do
    begin
      Ok := False;
      Detail := 'CRASH ' + E.ClassName + ': ' + E.Message;
    end;
  end;

  if IsError then
  begin
    Inc(ErrorTotal);
    if Ok then
      Inc(ErrorPassed);
  end
  else
  begin
    Inc(ValidTotal);
    if Ok then
      Inc(ValidPassed);
  end;

  if Known.IndexOf(AId) >= 0 then
  begin
    if Ok then
    begin
      Inc(NowPassing);
      Report.Add('NOW PASSES (remove from known failures): ' + AId);
    end
    else
      Inc(KnownFailing);
  end
  else if not Ok then
  begin
    Inc(Unexpected);
    Report.Add('FAIL ' + AId + ': ' + Detail);
    if Verbose and not IsError then
    begin
      Report.Add('  input:    ' + Visible(Input));
      Report.Add('  expected: ' + Visible(Expected));
      Report.Add('  actual:   ' + Visible(Actual));
    end;
  end;
end;

procedure Walk(const ADir, APrefix: string; ATopLevel: Boolean);
var
  Info: TSearchRec;
  Names: TStringList;
  I: Integer;
  Path: string;
begin
  Names := TStringList.Create;
  try
    Names.Sorted := True;
    if FindFirst(ADir + '*', faDirectory, Info) = 0 then
    try
      repeat
        if ((Info.Attr and faDirectory) <> 0) and (Info.Name <> '.') and (Info.Name <> '..') then
          Names.Add(Info.Name);
      until FindNext(Info) <> 0;
    finally
      FindClose(Info);
    end;
    for I := 0 to Names.Count - 1 do
    begin
      { name/ and tags/ only index the same cases again }
      if ATopLevel and ((Names[I] = 'name') or (Names[I] = 'tags') or (Names[I][1] = '.')) then
        Continue;
      Path := ADir + Names[I] + PathDelim;
      if FileExists(Path + 'in.yaml') then
        RunCase(Path, APrefix + Names[I])
      else
        Walk(Path, APrefix + Names[I] + '/', False);
    end;
  finally
    Names.Free;
  end;
end;

procedure LoadKnownFailures(const AFileName: string);
var
  Lines: TStringList;
  I: Integer;
  Line: string;
begin
  if (AFileName = '') or not FileExists(AFileName) then
    Exit;
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(AFileName);
    for I := 0 to Lines.Count - 1 do
    begin
      Line := Trim(Lines[I]);
      if Pos('#', Line) > 0 then
        Line := Trim(Copy(Line, 1, Pos('#', Line) - 1));
      if Line <> '' then
        Known.Add(Line);
    end;
  finally
    Lines.Free;
  end;
end;

var
  Root, KnownFile: string;
  I: Integer;
begin
  Root := '';
  KnownFile := '';
  Verbose := False;
  for I := 1 to ParamCount do
    if ParamStr(I) = '--verbose' then
      Verbose := True
    else if Root = '' then
      Root := ParamStr(I)
    else
      KnownFile := ParamStr(I);
  if Root = '' then
  begin
    WriteLn('Usage: YAMLTestSuite <suite-dir> [known-failures.txt] [--verbose]');
    Halt(2);
  end;
  Root := IncludeTrailingPathDelimiter(Root);

  Known := TStringList.Create;
  Report := TStringList.Create;
  try
    Known.Sorted := True;
    Known.Duplicates := dupIgnore;
    LoadKnownFailures(KnownFile);
    Walk(Root, '', True);

    for I := 0 to Report.Count - 1 do
      WriteLn(Report[I]);
    WriteLn;
    WriteLn(Format('Valid cases:   %d/%d pass', [ValidPassed, ValidTotal]));
    WriteLn(Format('Invalid cases: %d/%d rejected', [ErrorPassed, ErrorTotal]));
    WriteLn(Format('Known failures: %d listed, %d still failing, %d now passing',
      [Known.Count, KnownFailing, NowPassing]));
    WriteLn(Format('Unexpected failures: %d', [Unexpected]));
    if (Unexpected > 0) or (NowPassing > 0) then
      ExitCode := 1;
  finally
    Report.Free;
    Known.Free;
  end;
end.
