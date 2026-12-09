program FuzzParser;

{ Feeds every prefix of a small corpus, plus random mutations, to the scanner
  and the parser. Each input must parse or raise EYAMLParserException: no other
  exception, no runaway token or event stream. Build with range and overflow
  checks and heaptrc.

  Usage: FuzzParser [suite-dir]
  With a yaml-test-suite checkout, every prefix of every in.yaml and random
  mutations of it are run too. }

{$mode objfpc}{$H+}
{$R+}{$Q+}

uses
  SysUtils, Classes, YAML.Types, YAML.Scanner, YAML.Parser;

const
  Corpus: array[0..17] of string = (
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
    'a:'#13#10'  - b'#13#10'  - "c'#13#10'    d"'#13#10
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

procedure Run(const AInput: string);
begin
  Inc(Runs);
  Scan(AInput);
  Parse(AInput);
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
