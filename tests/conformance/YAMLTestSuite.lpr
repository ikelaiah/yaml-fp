program YAMLTestSuite;

{ Runs the yaml-test-suite cases against yaml-fp.

  Usage: YAMLTestSuite <suite-dir> [known-failures.txt] [--verbose]

  - A case with an `error` file passes when parsing raises EYAMLParserException.
  - Any other case passes when:
    - its events match `test.event` exactly;
    - it composes into documents and, with `in.json`, they equal the JSON values;
    - written back by the emitter (from its events, and from its node tree),
      it re-reads to exactly the same events, and writing again gives the same text;
    - written with PreserveStyle off, it re-reads to documents with the same meaning;
    - `out.yaml` and `emit.yaml`, when present, compose to the same documents.
  - IDs listed in known-failures.txt may fail; a listed case that passes is
    reported so the list stays honest.
  Exit code 0 when every unlisted case passes and no listed case passes. }

{$mode objfpc}{$H+}{$J-}

uses
  SysUtils, Classes, Math, YAML.Types, YAML.Parser, YAML.Composer, YAML.Emitter,
  YAML.Serializer, YAML.JSON;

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

{ ---- Comparing documents by meaning ---- }

{ Scalars mean the same when their kinds match and their values do: nulls
  always, booleans and numbers by value, strings by text }
function SameScalar(A, B: TYAMLScalar): Boolean;
begin
  if A.ScalarKind <> B.ScalarKind then
    Exit(False);
  case A.ScalarKind of
    yskNull: Result := True;
    yskBoolean: Result := A.AsBoolean = B.AsBoolean;
    yskFloat: Result := (A.AsFloat = B.AsFloat) or (IsNan(A.AsFloat) and IsNan(B.AsFloat));
    yskInteger:
      try
        Result := A.AsInteger = B.AsInteger;
      except
        on EYAMLException do
          Result := A.Value = B.Value;
      end;
  else
    Result := A.Value = B.Value;
  end;
end;

function SameNode(A, B: TYAMLNode; out AWhy: string): Boolean;
var
  I: Integer;
begin
  AWhy := '';
  if A.Kind <> B.Kind then
    AWhy := 'node kinds differ at ' + Describe(A)
  else if A.Anchor <> B.Anchor then
    AWhy := 'anchors differ at ' + Describe(A)
  else if A.Kind = ynkAlias then
  begin
    if TYAMLAlias(A).Name <> TYAMLAlias(B).Name then
      AWhy := 'aliases differ at ' + Describe(A);
  end
  else if A.ResolvedTag <> B.ResolvedTag then
    AWhy := Format('tags differ at %s: %s vs %s', [Describe(A), A.ResolvedTag, B.ResolvedTag])
  else
    case A.Kind of
      ynkScalar:
        if not SameScalar(TYAMLScalar(A), TYAMLScalar(B)) then
          AWhy := Format('values differ: "%s" vs "%s"', [TYAMLScalar(A).Value, TYAMLScalar(B).Value]);
      ynkSequence:
        if TYAMLSequence(A).Count <> TYAMLSequence(B).Count then
          AWhy := 'sequence lengths differ at ' + Describe(A)
        else
          for I := 0 to TYAMLSequence(A).Count - 1 do
            if not SameNode(TYAMLSequence(A)[I], TYAMLSequence(B)[I], AWhy) then
              Break;
      ynkMapping:
        if TYAMLMapping(A).Count <> TYAMLMapping(B).Count then
          AWhy := 'mapping sizes differ at ' + Describe(A)
        else
          for I := 0 to TYAMLMapping(A).Count - 1 do
            if not SameNode(TYAMLMapping(A).Keys[I], TYAMLMapping(B).Keys[I], AWhy) or
              not SameNode(TYAMLMapping(A).Values[I], TYAMLMapping(B).Values[I], AWhy) then
              Break;
    end;
  Result := AWhy = '';
end;

function SameStreams(A, B: TYAMLStream; out AWhy: string): Boolean;
var
  I: Integer;
begin
  AWhy := '';
  if A.Count <> B.Count then
    AWhy := Format('%d documents vs %d', [A.Count, B.Count])
  else
    for I := 0 to A.Count - 1 do
      if not SameNode(A[I].Root, B[I].Root, AWhy) then
        Break;
  Result := AWhy = '';
end;

{ ---- Runner ---- }

var
  Known, Report: TStringList;
  Verbose: Boolean;
  ValidTotal, ValidPassed, ErrorTotal, ErrorPassed, JSONTotal, JSONPassed: Integer;
  RoundTripPassed, NormalizedPassed, OutTotal, OutPassed, BridgePassed: Integer;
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

{ Two JSON values are equal: numbers by value, objects regardless of key order }
function SameJValue(A, B: TJValue; out AWhy: string): Boolean;
var
  I, J: Integer;
  X, Y: Double;
  CodeX, CodeY: Integer;
begin
  AWhy := '';
  if A.Kind <> B.Kind then
  begin
    AWhy := Format('expected a JSON kind %d, got %d (%s)', [Ord(A.Kind), Ord(B.Kind), B.Text]);
    Exit(False);
  end;
  case A.Kind of
    jkNumber:
      begin
        Val(A.Text, X, CodeX);
        Val(B.Text, Y, CodeY);
        Result := (CodeX = 0) and (CodeY = 0) and (X = Y);
      end;
    jkArray:
      begin
        Result := Length(A.Items) = Length(B.Items);
        for I := 0 to High(A.Items) do
          if Result then
            Result := SameJValue(A.Items[I], B.Items[I], AWhy);
      end;
    jkObject:
      begin
        Result := Length(A.Keys) = Length(B.Keys);
        for I := 0 to High(A.Keys) do
        begin
          if not Result then
            Break;
          J := 0;
          while (J <= High(B.Keys)) and (B.Keys[J] <> A.Keys[I]) do
            Inc(J);
          if J > High(B.Keys) then
          begin
            AWhy := Format('key "%s" is missing', [A.Keys[I]]);
            Exit(False);
          end;
          Result := SameJValue(A.Items[I], B.Items[J], AWhy);
        end;
      end;
  else
    Result := A.Text = B.Text;
  end;
  if not Result and (AWhy = '') then
    AWhy := Format('expected %s, got %s', [A.Text, B.Text]);
end;

{ YAML.JSON: every document written with YAMLToJSON must read back to its in.json value }
function CheckJSONBridge(const ADir: string; const AInput: RawByteString; out ADetail: string): Boolean;
var
  Stream: TYAMLStream;
  Reader, Ours: TJReader;
  Expected, Actual: TJValue;
  I: Integer;
  Why: string;
begin
  ADetail := '';
  Result := True;
  Stream := ComposeYAMLAll(AInput, DefaultYAMLParseOptions);
  Reader := TJReader.Create(ReadBytes(ADir + 'in.json'));
  try
    for I := 0 to Stream.Count - 1 do
    begin
      Expected := Reader.Next;
      if Expected = nil then
        Break;
      Actual := nil;
      try
        try
          Ours := TJReader.Create(YAMLToJSON(Stream[I].Root));
          try
            Actual := Ours.Next;
          finally
            Ours.Free;
          end;
        except
          on E: EYAMLException do
          begin
            ADetail := Format('json bridge: document %d: %s', [I + 1, E.Message]);
            Exit(False);
          end;
        end;
        if not SameJValue(Expected, Actual, Why) then
        begin
          ADetail := Format('json bridge: document %d: %s', [I + 1, Why]);
          Exit(False);
        end;
      finally
        Expected.Free;
        Actual.Free;
      end;
    end;
  finally
    Reader.Free;
    Stream.Free;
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

{ Emitting a valid case, from its events and from its node tree, must re-read to
  the same events; emitting the re-read events must give the same text again }
function CheckRoundTrip(const ADir: string; const AInput: RawByteString; out ADetail: string): Boolean;
var
  Expected, Text, Again: string;
  Stream: TYAMLStream;
  Output: TStringStream;

  function Same(const AWhat, AText: string): Boolean;
  var
    Actual: string;
  begin
    try
      Actual := YAMLEventsToText(AText);
    except
      on E: EYAMLParserException do
      begin
        ADetail := AWhat + ' output rejected: ' + E.Message;
        if Verbose then
          ADetail := ADetail + LineEnding + '  output: ' + Visible(AText);
        Exit(False);
      end;
    end;
    Result := Actual = Expected;
    if not Result then
    begin
      ADetail := AWhat + ' round trip: ' + FirstDifference(Expected, Actual);
      if Verbose then
        ADetail := ADetail + LineEnding + '  input:  ' + Visible(AInput) +
          LineEnding + '  output: ' + Visible(AText);
    end;
  end;

begin
  ADetail := '';
  Expected := StringReplace(ReadBytes(ADir + 'test.event'), #13#10, #10, [rfReplaceAll]);
  Text := EmitYAMLEvents(ParseYAMLEvents(AInput));
  if not Same('event', Text) then
    Exit(False);
  Again := EmitYAMLEvents(ParseYAMLEvents(Text));
  if Again <> Text then
  begin
    ADetail := 'output changes when written again: ' + FirstDifference(Text, Again);
    if Verbose then
      ADetail := ADetail + LineEnding + '  first:  ' + Visible(Text) + LineEnding + '  second: ' + Visible(Again);
    Exit(False);
  end;
  Stream := ComposeYAMLAll(AInput, DefaultYAMLParseOptions);
  try
    Text := SerializeYAMLStream(Stream, DefaultYAMLEmitOptions);
    Output := TStringStream.Create('');
    try
      SerializeYAMLStreamToStream(Stream, Output, DefaultYAMLEmitOptions);
      if Output.DataString <> Text then
      begin
        ADetail := 'stream output differs from text output: ' +
          FirstDifference(Text, Output.DataString);
        Exit(False);
      end;
    finally
      Output.Free;
    end;
  finally
    Stream.Free;
  end;
  Result := Same('node tree', Text);
end;

{ With PreserveStyle off the output may change style, never meaning }
function CheckNormalized(const AInput: RawByteString; out ADetail: string): Boolean;
var
  Options: TYAMLEmitOptions;
  Original, Reread: TYAMLStream;
  Text, Why: string;
begin
  ADetail := '';
  Options := DefaultYAMLEmitOptions;
  Options.PreserveStyle := False;
  Text := EmitYAMLEvents(ParseYAMLEvents(AInput), Options);
  Reread := nil;
  Original := ComposeYAMLAll(AInput, DefaultYAMLParseOptions);
  try
    try
      Reread := ComposeYAMLAll(Text, DefaultYAMLParseOptions);
    except
      on E: EYAMLParserException do
      begin
        ADetail := 'normalized output rejected: ' + E.Message;
        if Verbose then
          ADetail := ADetail + LineEnding + '  output: ' + Visible(Text);
        Exit(False);
      end;
    end;
    Result := SameStreams(Original, Reread, Why);
    if not Result then
    begin
      ADetail := 'normalized output: ' + Why;
      if Verbose then
        ADetail := ADetail + LineEnding + '  output: ' + Visible(Text);
    end;
  finally
    Reread.Free;
    Original.Free;
  end;
end;

{ out.yaml and emit.yaml (the suite's reference outputs) must mean the same as in.yaml }
function CheckReferenceOutputs(const ADir: string; const AInput: RawByteString;
  out ADetail: string): Boolean;
var
  Original, Other: TYAMLStream;
  Why, Name: string;
  Names: array[0..1] of string = ('out.yaml', 'emit.yaml');
begin
  ADetail := '';
  Result := True;
  Original := ComposeYAMLAll(AInput, DefaultYAMLParseOptions);
  try
    for Name in Names do
    begin
      if not FileExists(ADir + Name) then
        Continue;
      Inc(OutTotal);
      Other := nil;
      try
        try
          Other := ComposeYAMLAll(ReadBytes(ADir + Name), DefaultYAMLParseOptions);
          if SameStreams(Original, Other, Why) then
            Inc(OutPassed)
          else
          begin
            ADetail := Name + ': ' + Why;
            Result := False;
          end;
        except
          on E: EYAMLParserException do
          begin
            ADetail := Name + ' rejected: ' + E.Message;
            Result := False;
          end;
        end;
      finally
        Other.Free;
      end;
    end;
  finally
    Original.Free;
  end;
end;

procedure AddDetail(var ADetail: string; const AMore: string);
begin
  if AMore = '' then
    Exit;
  if ADetail <> '' then
    ADetail := ADetail + '; ';
  ADetail := ADetail + AMore;
end;

procedure RunCase(const ADir, AId: string);
var
  Input: RawByteString;
  Detail, DocDetail, MoreDetail: string;
  IsError, Ok, DocsOk, HasJSON, RoundTripOk, NormalizedOk, OutOk, BridgeOk: Boolean;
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

  { Writing is checked on valid cases that read correctly }
  if Ok and not IsError then
  begin
    try
      RoundTripOk := CheckRoundTrip(ADir, Input, MoreDetail);
      AddDetail(Detail, MoreDetail);
      NormalizedOk := CheckNormalized(Input, MoreDetail);
      AddDetail(Detail, MoreDetail);
      OutOk := CheckReferenceOutputs(ADir, Input, MoreDetail);
      AddDetail(Detail, MoreDetail);
      BridgeOk := True;
      if HasJSON then
      begin
        BridgeOk := CheckJSONBridge(ADir, Input, MoreDetail);
        AddDetail(Detail, MoreDetail);
        if BridgeOk then
          Inc(BridgePassed);
      end;
    except
      on E: Exception do
      begin
        WriteLn(StdErr, 'CRASH writing ', AId, ':');
        DumpExceptionBackTrace(StdErr);
        RoundTripOk := False;
        NormalizedOk := False;
        OutOk := False;
        BridgeOk := False;
        AddDetail(Detail, 'CRASH ' + E.ClassName + ': ' + E.Message);
      end;
    end;
    if RoundTripOk then
      Inc(RoundTripPassed);
    if NormalizedOk then
      Inc(NormalizedPassed);
    Ok := RoundTripOk and NormalizedOk and OutOk and BridgeOk;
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
    WriteLn(Format('Valid cases:   %d/%d pass (reading and writing)', [ValidPassed, ValidTotal]));
    WriteLn(Format('Invalid cases: %d/%d rejected', [ErrorPassed, ErrorTotal]));
    WriteLn(Format('JSON cases:    %d/%d match in.json', [JSONPassed, JSONTotal]));
    WriteLn(Format('Round trip:    %d/%d re-read to identical events and write stable text', [RoundTripPassed, ValidTotal]));
    WriteLn(Format('Normalized:    %d/%d keep their meaning with PreserveStyle off', [NormalizedPassed, ValidTotal]));
    WriteLn(Format('Reference:     %d/%d out.yaml and emit.yaml files mean the same as in.yaml', [OutPassed, OutTotal]));
    WriteLn(Format('JSON bridge:   %d/%d YAMLToJSON outputs equal in.json', [BridgePassed, JSONTotal]));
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
