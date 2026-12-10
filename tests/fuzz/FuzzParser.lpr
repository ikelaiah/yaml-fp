program FuzzParser;

{ Feeds every prefix of a small corpus, plus random mutations, to the scanner,
  parser and composer, then calls every accessor on the resulting nodes. Each
  input must parse or raise EYAMLParserException: no other exception, no
  runaway token or event stream. Every input that parses is written back by
  the emitter, from its events and from its node tree, and must re-read to the
  same events. Each document is also converted to JSON and back, and the YAML
  that comes back must parse. Build with range and overflow checks and heaptrc.

  Usage: FuzzParser [suite-dir]
  With a yaml-test-suite checkout, every prefix of every in.yaml and random
  mutations of it are run too. }

{$mode objfpc}{$H+}
{$R+}{$Q+}

uses
  SysUtils, Classes, YAML.Types, YAML.Scanner, YAML.Parser, YAML.Composer, YAML.Emitter,
  YAML.Serializer, YAML.JSON;

const
  Corpus: array[0..19] of string = (
    'a: 1'#10'b:'#10'  c: 2'#10'd: 3',
    'key:'#10'- a'#10'- b',
    '%YAML 1.2'#10'%TAG !e! tag:example.com,2000:'#10'---'#10'!e!foo bar',
    '&a a: b'#10'c: *a',
    '[&a x, *a, !!str, !<tag:x> y]',
    '"a\tb\x41é\U0001F600\n"',
    '"a'#10'  b\'#10'   c'#10#10' d"',
    '''it''''s'''#10,
    '{a: 1, b: [x, y], "c":2, ? d}',
    '{ multi'#10'  line: value}',
    'a: |2-'#10'   x'#10'  y'#10#10'b: >+'#10' f'#10#10'   m'#10' l'#10#10,
    '--- |'#10'foo'#10'...'#10'--- >'#10' bar',
    '- - a'#10'  - b'#10'- c: 1'#10'  d: 2',
    '? a'#10': b'#10'? [c]'#10': {d: e}',
    #9'[a,'#10#9'b]'#10,
    'a: b # c'#10'# d'#10'e: "f"'#9'# g',
    '%FOO bar'#10'---'#10'scalar'#10'%YAML 1.2',
    'a:'#13#10'  - b'#13#10'  - "c'#13#10'    d"'#13#10,
    'k1: 1'#10'k2: 0x1F'#10'k3: 0o17'#10'k4: -.inf'#10'k5: .nan'#10'k6: true'#10'k7: ~'#10'k8: 1e3'#10
      + 'k9: &a [1, 2]'#10'k10: *a'#10'k11: x'#10'k12: y'#10'k13: z'#10'k14: "q"'#10'k15: 9223372036854775808'#10
      + 'k16: 16'#10'k17: 17'#10'k18: 18'#10'k19: k1'#10,
    '--- !!map'#10'? !!str a'#10': !!int 12'#10'b: !local {c: &r [*r]}'#10'd: ! 1'#10
  );
  Specials: string = ' :-?#[]{},&*!|>''"%@`'#9#10#13'\.';

var
  Runs, Rejected, SuiteFiles: Integer;

procedure Crash(const AStage: string; E: Exception; const AInput: string);
begin
  WriteLn('CRASH in ', AStage, ' ', E.ClassName, ': ', E.Message);
  WriteLn('  input: ', StringReplace(StringReplace(AInput, #10, '\n', [rfReplaceAll]), #9, '\t', [rfReplaceAll]));
  Halt(1);
end;

procedure Scan(const AInput: string);
var
  Scanner: TYAMLScanner;
  Count: Integer;
begin
  try
    Scanner := TYAMLScanner.Create(AInput);
    try
      Count := 0;
      while Scanner.Next.Kind <> ytkStreamEnd do
      begin
        Inc(Count);
        if Count > 100000 then
          raise Exception.Create('runaway token stream');
      end;
    finally
      Scanner.Free;
    end;
  except
    on E: EYAMLParserException do ;
    on E: Exception do
      Crash('scanner', E, AInput);
  end;
end;

procedure Parse(const AInput: string);
var
  Parser: TYAMLParser;
  Count: Integer;
begin
  try
    Parser := TYAMLParser.Create(AInput);
    try
      Count := 0;
      while Parser.Next.Kind <> yevStreamEnd do
      begin
        Inc(Count);
        if Count > 100000 then
          raise Exception.Create('runaway event stream');
      end;
    finally
      Parser.Free;
    end;
  except
    on E: EYAMLParserException do
      Inc(Rejected);
    on E: Exception do
      Crash('parser', E, AInput);
  end;
end;

{ Calls every accessor on every node; aliases are not followed into, so cycles end }
procedure Walk(ANode: TYAMLNode; ADepth: Integer);
var
  I: Integer;
  Map: TYAMLMapping;
begin
  if (ANode = nil) or (ADepth > 1000) then
    Exit;
  try ANode.AsString; except on E: EYAMLException do ; end;
  try ANode.AsInteger; except on E: EYAMLException do ; end;
  try ANode.AsFloat; except on E: EYAMLException do ; end;
  try ANode.AsBoolean; except on E: EYAMLException do ; end;
  try ANode.AsDateTime; except on E: EYAMLException do ; end;
  ANode.ResolvedTag;
  ANode.IsNull;
  if ANode is TYAMLSequence then
    for I := 0 to TYAMLSequence(ANode).Count - 1 do
      Walk(TYAMLSequence(ANode)[I], ADepth + 1)
  else if ANode is TYAMLMapping then
  begin
    Map := TYAMLMapping(ANode);
    for I := 0 to Map.Count - 1 do
    begin
      Map.FindPath([Map.KeyText[I]]);
      Walk(Map.Keys[I], ADepth + 1);
      Walk(Map.Values[I], ADepth + 1);
    end;
  end;
end;

{ YAML -> JSON may refuse (no JSON form, too many aliases); what it writes
  must come back through JSON -> YAML as YAML that parses }
procedure ConvertToJSON(ANode: TYAMLNode);
var
  Options: TYAMLJSONOptions;
  JSON: string;
begin
  Options := DefaultYAMLJSONOptions;
  Options.MaxAliasExpansion := 10000;
  try
    JSON := YAMLToJSON(ANode, Options);
  except
    on E: EYAMLException do
      Exit;
  end;
  try
    ComposeYAMLAll(JSONTextToYAML(JSON), DefaultYAMLParseOptions).Free;
  except
    on E: Exception do
      Crash('json round trip', E, JSON);
  end;
end;

procedure Compose(const AInput: string);
var
  Stream: TYAMLStream;
  I: Integer;
begin
  try
    Stream := ComposeYAMLAll(AInput, DefaultYAMLParseOptions);
    try
      for I := 0 to Stream.Count - 1 do
      begin
        Walk(Stream[I].Root, 0);
        ConvertToJSON(Stream[I].Root);
      end;
    finally
      Stream.Free;
    end;
  except
    on E: EYAMLParserException do ;
    on E: Exception do
      Crash('composer', E, AInput);
  end;
end;

function Visible(const AText: string): string;
begin
  Result := StringReplace(StringReplace(AText, #10, '\n', [rfReplaceAll]), #9, '\t', [rfReplaceAll]);
end;

{ Writes the input back three ways: from its events and from its node tree (both
  must re-read to the same events), and normalized (must still read) }
procedure Emit(const AInput: string);
var
  Expected, Text: string;
  Options: TYAMLEmitOptions;
  Stream: TYAMLStream;
begin
  try
    Expected := YAMLEventsToText(AInput);
  except
    on E: EYAMLParserException do
      Exit;
  end;
  try
    Text := EmitYAMLEvents(ParseYAMLEvents(AInput));
    if YAMLEventsToText(Text) <> Expected then
      raise Exception.Create('events changed by the event round trip; output: ' + Visible(Text));

    try
      Stream := ComposeYAMLAll(AInput, DefaultYAMLParseOptions);
    except
      on E: EYAMLParserException do
        Exit;  // e.g. duplicate keys: no tree to write
    end;
    try
      Text := SerializeYAMLStream(Stream, DefaultYAMLEmitOptions);
    finally
      Stream.Free;
    end;
    if YAMLEventsToText(Text) <> Expected then
      raise Exception.Create('events changed by the node tree round trip; output: ' + Visible(Text));

    Options := DefaultYAMLEmitOptions;
    Options.PreserveStyle := False;
    Text := EmitYAMLEvents(ParseYAMLEvents(AInput), Options);
    ComposeYAMLAll(Text, DefaultYAMLParseOptions).Free;
  except
    on E: Exception do
      Crash('emitter', E, AInput);
  end;
end;

procedure Run(const AInput: string);
begin
  Inc(Runs);
  Scan(AInput);
  Parse(AInput);
  Compose(AInput);
  Emit(AInput);
end;

function Mutate(const AInput: string): string;
var
  K, P: Integer;
begin
  Result := AInput;
  for K := 1 to 1 + Random(2) do
  begin
    if Result = '' then
      Exit;
    P := 1 + Random(Length(Result));
    case Random(3) of
      0: Result[P] := Specials[1 + Random(Length(Specials))];
      1: Insert(Specials[1 + Random(Length(Specials))], Result, P);
      2: Delete(Result, P, 1);
    end;
  end;
end;

function ReadBytes(const AFileName: string): string;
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

{ Mutates every in.yaml below ADir }
procedure FuzzSuite(const ADir: string);
var
  Info: TSearchRec;
  Input: string;
  J: Integer;
begin
  if FileExists(ADir + 'in.yaml') then
  begin
    Input := ReadBytes(ADir + 'in.yaml');
    for J := 0 to Length(Input) do
      Run(Copy(Input, 1, J));
    for J := 1 to 200 do
      Run(Mutate(Input));
    Inc(SuiteFiles);
  end;
  if FindFirst(ADir + '*', faDirectory, Info) = 0 then
  try
    repeat
      if ((Info.Attr and faDirectory) <> 0) and (Info.Name[1] <> '.')
        and (Info.Name <> 'name') and (Info.Name <> 'tags') then
        FuzzSuite(ADir + Info.Name + PathDelim);
    until FindNext(Info) <> 0;
  finally
    FindClose(Info);
  end;
end;

var
  I, J: Integer;
begin
  RandSeed := 12345;
  for I := Low(Corpus) to High(Corpus) do
  begin
    { every prefix }
    for J := 0 to Length(Corpus[I]) do
      Run(Copy(Corpus[I], 1, J));
    { random single and double mutations }
    for J := 1 to 3000 do
      Run(Mutate(Corpus[I]));
  end;
  if ParamCount > 0 then
    FuzzSuite(IncludeTrailingPathDelimiter(ParamStr(1)));
  WriteLn('runs: ', Runs, ', rejected: ', Rejected, ', suite files: ', SuiteFiles, ', no crashes');
end.
