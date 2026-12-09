program FuzzScanner;

{ Feeds every prefix of a small corpus, plus random mutations, to the scanner.
  Each input must scan or raise EYAMLParserException: no other exception, no
  runaway token stream. Build with range and overflow checks and heaptrc. }

{$mode objfpc}{$H+}
{$R+}{$Q+}

uses
  SysUtils, YAML.Types, YAML.Scanner;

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
  Runs, Rejected: Integer;

procedure Scan(const AInput: string);
var
  Scanner: TYAMLScanner;
  Count: Integer;
begin
  Inc(Runs);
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
    on E: EYAMLParserException do
      Inc(Rejected);
    on E: Exception do
    begin
      WriteLn('CRASH ', E.ClassName, ': ', E.Message);
      WriteLn('  input: ', StringReplace(StringReplace(AInput, #10, '\n', [rfReplaceAll]), #9, '\t', [rfReplaceAll]));
      Halt(1);
    end;
  end;
end;

var
  I, J, K, P: Integer;
  S: string;
begin
  RandSeed := 12345;
  for I := Low(Corpus) to High(Corpus) do
  begin
    { every prefix }
    for J := 0 to Length(Corpus[I]) do
      Scan(Copy(Corpus[I], 1, J));
    { random single and double mutations }
    for J := 1 to 3000 do
    begin
      S := Corpus[I];
      for K := 1 to 1 + Random(2) do
      begin
        P := 1 + Random(Length(S));
        case Random(3) of
          0: S[P] := Specials[1 + Random(Length(Specials))];
          1: Insert(Specials[1 + Random(Length(Specials))], S, P);
          2: Delete(S, P, 1);
        end;
      end;
      Scan(S);
    end;
  end;
  WriteLn('runs: ', Runs, ', rejected: ', Rejected, ', no crashes');
end.
