program YAMLTestSuite;

{ Runs the yaml-test-suite cases against yaml-fp.

  Usage: YAMLTestSuite <suite-dir> [known-failures.txt] [--verbose]

  - A case with an `error` file passes when parsing raises EYAMLParserException.
  - Any other case passes when its events match `test.event` exactly, it
    composes into documents without error, and, when it has `in.json`, the
    documents equal those JSON values.
  - IDs listed in known-failures.txt may fail; a listed case that passes is
    reported so the list stays honest.
  Exit code 0 when every unlisted case passes and no listed case passes. }

{$mode objfpc}{$H+}{$J-}

uses
  SysUtils, Classes, Math, YAML.Types, YAML.Parser, YAML.Composer;

{ ---- Minimal JSON reader for in.json (several values may follow each other) ---- }

type
  TJSONKind = (jkNull, jkBool, jkNumber, jkString, jkArray, jkObject);

  TJValue = class
  public
    Kind: TJSONKind;
    Text: string;               // bool: true/false; number: as written; string: decoded
    Items: array of TJValue;    // array items or object values
    Keys: array of string;      // object keys
    destructor Destroy; override;
  end;

  EJSON = class(Exception);

  TJReader = class
  private
    FText: string;
    FPos: Integer;
    procedure SkipSpace;
    function Peek: Char;
    procedure Expect(AChar: Char);
    function ReadString: string;
    function ReadValue: TJValue;
  public
    constructor Create(const AText: string);
    { Next value, or nil at the end }
    function Next: TJValue;
  end;

destructor TJValue.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(Items) do
    Items[I].Free;
  inherited Destroy;
end;

constructor TJReader.Create(const AText: string);
begin
  inherited Create;
  FText := AText;
  FPos := 1;
end;

procedure TJReader.SkipSpace;
begin
  while (FPos <= Length(FText)) and (FText[FPos] in [' ', #9, #10, #13]) do
    Inc(FPos);
end;

function TJReader.Peek: Char;
begin
  SkipSpace;
  if FPos > Length(FText) then
    Result := #0
  else
    Result := FText[FPos];
end;

procedure TJReader.Expect(AChar: Char);
begin
  if Peek <> AChar then
    raise EJSON.CreateFmt('JSON: expected %s at %d', [AChar, FPos]);
  Inc(FPos);
end;

procedure AddUTF8(var AText: string; ACode: Cardinal);
begin
  if ACode < $80 then
    AText := AText + Chr(ACode)
  else if ACode < $800 then
    AText := AText + Chr($C0 or (ACode shr 6)) + Chr($80 or (ACode and $3F))
  else if ACode < $10000 then
    AText := AText + Chr($E0 or (ACode shr 12)) + Chr($80 or ((ACode shr 6) and $3F))
      + Chr($80 or (ACode and $3F))
  else
    AText := AText + Chr($F0 or (ACode shr 18)) + Chr($80 or ((ACode shr 12) and $3F))
      + Chr($80 or ((ACode shr 6) and $3F)) + Chr($80 or (ACode and $3F));
end;

function TJReader.ReadString: string;
var
  Code, Low: Cardinal;
begin
  Result := '';
  Expect('"');
  while True do
  begin
    if FPos > Length(FText) then
      raise EJSON.Create('JSON: unterminated string');
    case FText[FPos] of
      '"':
        begin
          Inc(FPos);
          Exit;
        end;
      '\':
        begin
          Inc(FPos);
          case FText[FPos] of
            '"', '\', '/': Result := Result + FText[FPos];
            'b': Result := Result + #8;
            'f': Result := Result + #12;
            'n': Result := Result + #10;
            'r': Result := Result + #13;
            't': Result := Result + #9;
            'u':
              begin
                Code := StrToInt('$' + Copy(FText, FPos + 1, 4));
                Inc(FPos, 4);
                if (Code >= $D800) and (Code < $DC00) and (Copy(FText, FPos + 1, 2) = '\u') then
                begin
                  Low := StrToInt('$' + Copy(FText, FPos + 3, 4));
                  Inc(FPos, 6);
                  Code := $10000 + ((Code - $D800) shl 10) + (Low - $DC00);
                end;
                AddUTF8(Result, Code);
              end;
          else
            raise EJSON.Create('JSON: bad escape');
          end;
          Inc(FPos);
        end;
    else
      Result := Result + FText[FPos];
      Inc(FPos);
    end;
  end;
end;

function TJReader.ReadValue: TJValue;
var
  Start: Integer;
begin
  Result := TJValue.Create;
  try
    case Peek of
      '{':
        begin
          Result.Kind := jkObject;
          Inc(FPos);
          if Peek <> '}' then
            repeat
              SetLength(Result.Keys, Length(Result.Keys) + 1);
              Result.Keys[High(Result.Keys)] := ReadString;
              Expect(':');
              SetLength(Result.Items, Length(Result.Items) + 1);
              Result.Items[High(Result.Items)] := ReadValue();
              if Peek = ',' then
                Inc(FPos)
              else
                Break;
            until False;
          Expect('}');
        end;
      '[':
        begin
          Result.Kind := jkArray;
          Inc(FPos);
          if Peek <> ']' then
            repeat
              SetLength(Result.Items, Length(Result.Items) + 1);
              Result.Items[High(Result.Items)] := ReadValue();
              if Peek = ',' then
                Inc(FPos)
              else
                Break;
            until False;
          Expect(']');
        end;
      '"':
        begin
          Result.Kind := jkString;
          Result.Text := ReadString;
        end;
      't', 'f', 'n':
        begin
          if Copy(FText, FPos, 4) = 'true' then
          begin
            Result.Kind := jkBool;
            Result.Text := 'true';
            Inc(FPos, 4);
          end
          else if Copy(FText, FPos, 5) = 'false' then
          begin
            Result.Kind := jkBool;
            Result.Text := 'false';
            Inc(FPos, 5);
          end
          else if Copy(FText, FPos, 4) = 'null' then
          begin
            Result.Kind := jkNull;
            Inc(FPos, 4);
          end
          else
            raise EJSON.Create('JSON: bad literal');
        end;
    else
      Result.Kind := jkNumber;
      Start := FPos;
      while (FPos <= Length(FText)) and (FText[FPos] in ['-', '+', '.', 'e', 'E', '0'..'9']) do
        Inc(FPos);
      if FPos = Start then
        raise EJSON.CreateFmt('JSON: unexpected character at %d', [FPos]);
      Result.Text := Copy(FText, Start, FPos - Start);
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TJReader.Next: TJValue;
begin
  if Peek = #0 then
    Result := nil
  else
    Result := ReadValue;
end;

{ ---- Tree vs JSON comparison ---- }

function Describe(ANode: TYAMLNode): string;
begin
  case ANode.Kind of
    ynkScalar: Result := Format('scalar %d "%s"', [Ord(TYAMLScalar(ANode).ScalarKind), TYAMLScalar(ANode).Value]);
    ynkSequence: Result := Format('sequence of %d', [TYAMLSequence(ANode).Count]);
    ynkMapping: Result := Format('mapping of %d', [TYAMLMapping(ANode).Count]);
  else
    Result := 'alias';
  end;
end;

function SameNumber(ANode: TYAMLScalar; const AText: string): Boolean;
var
  JInt: Int64;
  JFloat, NFloat: Double;
  Code: Integer;
begin
  Result := False;
  if not (ANode.ScalarKind in [yskInteger, yskFloat]) then
    Exit;
  if (ANode.ScalarKind = yskInteger) and (LastDelimiter('.eE', AText) = 0)
    and TryStrToInt64(AText, JInt) then
    Exit(ANode.AsInteger = JInt);
  Val(AText, JFloat, Code);
  if Code <> 0 then
    Exit;
  NFloat := ANode.AsFloat;
  Result := (NFloat = JFloat) or (Abs(NFloat - JFloat) <= 1e-12 * Max(Abs(NFloat), Abs(JFloat)));
end;

function SameValue(ANode: TYAMLNode; AValue: TJValue; ADepth: Integer; out AWhy: string): Boolean;
var
  I, Index: Integer;
  Seq: TYAMLSequence;
  Map: TYAMLMapping;
  Scalar: TYAMLScalar;
begin
  AWhy := '';
  if ADepth > 200 then
  begin
    AWhy := 'too deep (recursive alias?)';
    Exit(False);
  end;
  ANode := ANode.Resolved;
  Result := False;
  case AValue.Kind of
    jkNull, jkBool, jkNumber, jkString:
      begin
        if not (ANode is TYAMLScalar) then
        begin
          AWhy := 'expected a scalar, got ' + Describe(ANode);
          Exit;
        end;
        Scalar := TYAMLScalar(ANode);
        case AValue.Kind of
          jkNull: Result := Scalar.ScalarKind = yskNull;
          jkBool: Result := (Scalar.ScalarKind = yskBoolean) and (Scalar.AsBoolean = (AValue.Text = 'true'));
          jkNumber: Result := SameNumber(Scalar, AValue.Text);
          jkString: Result := (Scalar.ScalarKind = yskString) and (Scalar.Value = AValue.Text);
        end;
        if not Result then
          AWhy := Format('expected JSON %d "%s", got %s', [Ord(AValue.Kind), AValue.Text, Describe(ANode)]);
      end;
    jkArray:
      begin
        if not (ANode is TYAMLSequence) then
        begin
          AWhy := 'expected a sequence, got ' + Describe(ANode);
          Exit;
        end;
        Seq := TYAMLSequence(ANode);
        if Seq.Count <> Length(AValue.Items) then
        begin
          AWhy := Format('expected %d items, got %d', [Length(AValue.Items), Seq.Count]);
          Exit;
        end;
        for I := 0 to Seq.Count - 1 do
          if not SameValue(Seq[I], AValue.Items[I], ADepth + 1, AWhy) then
          begin
            AWhy := Format('[%d] %s', [I, AWhy]);
            Exit;
          end;
        Result := True;
      end;
    jkObject:
      begin
        if not (ANode is TYAMLMapping) then
        begin
          AWhy := 'expected a mapping, got ' + Describe(ANode);
          Exit;
        end;
        Map := TYAMLMapping(ANode);
        if Map.Count <> Length(AValue.Keys) then
        begin
          AWhy := Format('expected %d pairs, got %d', [Length(AValue.Keys), Map.Count]);
          Exit;
        end;
        for I := 0 to High(AValue.Keys) do
        begin
          Index := Map.IndexOf(AValue.Keys[I]);
          if Index < 0 then
          begin
            AWhy := Format('key "%s" missing', [AValue.Keys[I]]);
            Exit;
          end;
          if not SameValue(Map.Values[Index], AValue.Items[I], ADepth + 1, AWhy) then
          begin
            AWhy := Format('.%s %s', [AValue.Keys[I], AWhy]);
            Exit;
          end;
        end;
        Result := True;
      end;
  end;
end;

function CompareJSON(AStream: TYAMLStream; const AJSON: string; out AWhy: string): Boolean;
var
  Reader: TJReader;
  Value: TJValue;
  Index: Integer;
begin
  Result := True;
  AWhy := '';
  Index := 0;
  Reader := TJReader.Create(AJSON);
  try
    repeat
      Value := Reader.Next;
      if Value = nil then
        Break;
      try
        if Index >= AStream.Count then
        begin
          AWhy := Format('expected more than %d documents', [AStream.Count]);
          Exit(False);
        end;
        if not SameValue(AStream[Index].Root, Value, 0, AWhy) then
        begin
          AWhy := Format('document %d: %s', [Index + 1, AWhy]);
          Exit(False);
        end;
      finally
        Value.Free;
      end;
      Inc(Index);
    until False;
    if Index <> AStream.Count then
    begin
      AWhy := Format('expected %d documents, got %d', [Index, AStream.Count]);
      Result := False;
    end;
  finally
    Reader.Free;
  end;
end;

{ ---- Runner ---- }

var
  Known, Report: TStringList;
  Verbose: Boolean;
  ValidTotal, ValidPassed, ErrorTotal, ErrorPassed, JSONTotal, JSONPassed: Integer;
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

{ Events must match test.event, or parsing must fail for error cases }
function CheckEvents(const ADir: string; const AInput: RawByteString; AIsError: Boolean;
  out ADetail: string): Boolean;
var
  Expected, Actual: string;
begin
  ADetail := '';
  Expected := '';
  Actual := '';
  try
    Actual := YAMLEventsToText(AInput);
    if AIsError then
    begin
      ADetail := 'accepted invalid YAML';
      Exit(False);
    end;
    Expected := StringReplace(ReadBytes(ADir + 'test.event'), #13#10, #10, [rfReplaceAll]);
    Result := Actual = Expected;
    if not Result then
    begin
      ADetail := 'events: ' + FirstDifference(Expected, Actual);
      if Verbose then
        ADetail := ADetail + LineEnding + '  input:    ' + Visible(AInput)
          + LineEnding + '  expected: ' + Visible(Expected)
          + LineEnding + '  actual:   ' + Visible(Actual);
    end;
  except
    on E: EYAMLParserException do
    begin
      Result := AIsError;
      if not Result then
        ADetail := 'rejected: ' + E.Message;
    end;
  end;
end;

{ Valid cases must compose; with in.json, the documents must equal the JSON values.
  Error cases must fail to compose too. }
function CheckDocuments(const ADir: string; const AInput: RawByteString; AIsError: Boolean;
  out ADetail: string; out AHasJSON: Boolean): Boolean;
var
  Stream: TYAMLStream;
  Why: string;
begin
  ADetail := '';
  AHasJSON := (not AIsError) and FileExists(ADir + 'in.json');
  try
    Stream := ComposeYAMLAll(AInput, DefaultYAMLParseOptions);
  except
    on E: EYAMLParserException do
    begin
      Result := AIsError;
      if not Result then
        ADetail := 'compose rejected: ' + E.Message;
      Exit;
    end;
  end;
  try
    if AIsError then
    begin
      ADetail := 'composed invalid YAML';
      Exit(False);
    end;
    Result := True;
    if AHasJSON then
    begin
      Result := CompareJSON(Stream, ReadBytes(ADir + 'in.json'), Why);
      if not Result then
        ADetail := 'json: ' + Why;
    end;
  finally
    Stream.Free;
  end;
end;

procedure RunCase(const ADir, AId: string);
var
  Input: RawByteString;
  Detail, DocDetail: string;
  IsError, Ok, DocsOk, HasJSON: Boolean;
begin
  Input := ReadBytes(ADir + 'in.yaml');
  IsError := FileExists(ADir + 'error');
  try
    Ok := CheckEvents(ADir, Input, IsError, Detail);
    DocsOk := CheckDocuments(ADir, Input, IsError, DocDetail, HasJSON);
  except
    on E: Exception do
    begin
      WriteLn(StdErr, 'CRASH in ', AId, ':');
      DumpExceptionBackTrace(StdErr);
      Ok := False;
      DocsOk := False;
      HasJSON := False;
      Detail := 'CRASH ' + E.ClassName + ': ' + E.Message;
      DocDetail := '';
    end;
  end;
  if HasJSON then
  begin
    Inc(JSONTotal);
    if DocsOk then
      Inc(JSONPassed);
  end;
  if not DocsOk then
  begin
    if Detail <> '' then
      Detail := Detail + '; ';
    Detail := Detail + DocDetail;
  end;
  Ok := Ok and DocsOk;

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
    WriteLn(Format('Valid cases:   %d/%d pass (events, documents and JSON)', [ValidPassed, ValidTotal]));
    WriteLn(Format('Invalid cases: %d/%d rejected', [ErrorPassed, ErrorTotal]));
    WriteLn(Format('JSON cases:    %d/%d match in.json', [JSONPassed, JSONTotal]));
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
