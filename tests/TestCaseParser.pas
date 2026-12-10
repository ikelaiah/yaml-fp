unit TestCaseParser;

(* Parser (event stream) tests. Events use the yaml-test-suite notation:
    +STR -STR  +DOC [---] -DOC [...]  +MAP [{}] -MAP  +SEQ [[]] -SEQ
    =VAL [&anchor] [<tag>] :plain 'single "double |literal >folded
    =ALI *anchor *)

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, fpcunit, testregistry, YAML.Types, YAML.Parser;

type
  TYAMLParserTestCase = class(TTestCase)
  private
    procedure AssertEvents(const AYAML: RawByteString; const AEvents: array of string);
    procedure AssertParseError(const AYAML: RawByteString; ALine: Integer = 0);
  published
    procedure Test90_StreamsAndDocuments;
    procedure Test91_BlockMapping;
    procedure Test92_IndentlessSequence;
    procedure Test93_EmptyKeysAndValues;
    procedure Test94_FlowPairs;
    procedure Test95_FlowCollectionAsKey;
    procedure Test96_TagResolution;
    procedure Test97_AnchorsAndAliases;
    procedure Test98_UndefinedAliasRejected;
    procedure Test99_UndefinedTagHandleRejected;
    procedure Test100_DirectiveErrors;
    procedure Test101_BareDocumentAfterExplicitEnd;
    procedure Test102_DocumentBoundaryErrors;
    procedure Test103_UnclosedAndMisplacedNodes;
    procedure Test104_EventPositions;
    procedure Test105_PeekDoesNotConsume;
    procedure Test181_KeysInsertedIntoLongTokenQueues;
  end;

implementation

const
  LF = #10;

function Visible(const AText: string): string;
begin
  Result := StringReplace(AText, LF, '\n', [rfReplaceAll]);
end;

procedure TYAMLParserTestCase.AssertEvents(const AYAML: RawByteString; const AEvents: array of string);
var
  Expected: string;
  I: Integer;
begin
  Expected := '+STR' + LF;
  for I := 0 to High(AEvents) do
    Expected := Expected + AEvents[I] + LF;
  Expected := Expected + '-STR' + LF;
  AssertEquals(Visible(AYAML), Visible(Expected), Visible(YAMLEventsToText(AYAML)));
end;

procedure TYAMLParserTestCase.AssertParseError(const AYAML: RawByteString; ALine: Integer);
var
  Events: string;
begin
  try
    Events := YAMLEventsToText(AYAML);
  except
    on E: EYAMLParserException do
    begin
      if ALine > 0 then
        AssertEquals('Error line for ' + Visible(AYAML) + ' (' + E.Message + ')', ALine, E.Line);
      Exit;
    end;
  end;
  Fail('Expected a parse error for ' + Visible(AYAML) + ' but got: ' + Visible(Events));
end;

procedure TYAMLParserTestCase.Test90_StreamsAndDocuments;
begin
  AssertEvents('', []);
  AssertEvents('# only a comment' + LF, []);
  AssertEvents('a', ['+DOC', '=VAL :a', '-DOC']);
  AssertEvents('--- a' + LF + '...' + LF, ['+DOC ---', '=VAL :a', '-DOC ...']);
  AssertEvents('---' + LF + '---' + LF, ['+DOC ---', '=VAL :', '-DOC', '+DOC ---', '=VAL :', '-DOC']);
  AssertEvents('...' + LF, []);
end;

procedure TYAMLParserTestCase.Test91_BlockMapping;
begin
  AssertEvents('a: 1' + LF + 'b: [x, y]',
    ['+DOC', '+MAP', '=VAL :a', '=VAL :1', '=VAL :b', '+SEQ []', '=VAL :x', '=VAL :y', '-SEQ', '-MAP', '-DOC']);
  AssertEvents('---' + LF + 'a: b', ['+DOC ---', '+MAP', '=VAL :a', '=VAL :b', '-MAP', '-DOC']);
end;

procedure TYAMLParserTestCase.Test92_IndentlessSequence;
begin
  AssertEvents('k:' + LF + '- a' + LF + '- b',
    ['+DOC', '+MAP', '=VAL :k', '+SEQ', '=VAL :a', '=VAL :b', '-SEQ', '-MAP', '-DOC']);
end;

procedure TYAMLParserTestCase.Test93_EmptyKeysAndValues;
begin
  AssertEvents(': a' + LF + 'b:',
    ['+DOC', '+MAP', '=VAL :', '=VAL :a', '=VAL :b', '=VAL :', '-MAP', '-DOC']);
  AssertEvents('- ' + LF + '- x', ['+DOC', '+SEQ', '=VAL :', '=VAL :x', '-SEQ', '-DOC']);
  AssertEvents('{a, b: }', ['+DOC', '+MAP {}', '=VAL :a', '=VAL :', '=VAL :b', '=VAL :', '-MAP', '-DOC']);
end;

procedure TYAMLParserTestCase.Test94_FlowPairs;
begin
  AssertEvents('[a: b, : c]',
    ['+DOC', '+SEQ []', '+MAP {}', '=VAL :a', '=VAL :b', '-MAP', '+MAP {}', '=VAL :', '=VAL :c', '-MAP', '-SEQ', '-DOC']);
  AssertEvents('{: v}', ['+DOC', '+MAP {}', '=VAL :', '=VAL :v', '-MAP', '-DOC']);
end;

procedure TYAMLParserTestCase.Test95_FlowCollectionAsKey;
begin
  AssertEvents('[a, b]: c',
    ['+DOC', '+MAP', '+SEQ []', '=VAL :a', '=VAL :b', '-SEQ', '=VAL :c', '-MAP', '-DOC']);
end;

procedure TYAMLParserTestCase.Test96_TagResolution;
begin
  AssertEvents('%TAG !e! tag:e.com,2000:' + LF + '--- !e!x &a b',
    ['+DOC ---', '=VAL &a <tag:e.com,2000:x> :b', '-DOC']);
  AssertEvents('!!str a', ['+DOC', '=VAL <tag:yaml.org,2002:str> :a', '-DOC']);
  AssertEvents('! a', ['+DOC', '=VAL <!> :a', '-DOC']);
  AssertEvents('!local a', ['+DOC', '=VAL <!local> :a', '-DOC']);
  AssertEvents('!<tag:x> a', ['+DOC', '=VAL <tag:x> :a', '-DOC']);
  AssertEvents('%TAG ! tag:p,2000:' + LF + '--- !x a', ['+DOC ---', '=VAL <tag:p,2000:x> :a', '-DOC']);
  AssertEvents('- !!map' + LF + '  a: b',
    ['+DOC', '+SEQ', '+MAP <tag:yaml.org,2002:map>', '=VAL :a', '=VAL :b', '-MAP', '-SEQ', '-DOC']);
end;

procedure TYAMLParserTestCase.Test97_AnchorsAndAliases;
begin
  AssertEvents('- &a x' + LF + '- *a', ['+DOC', '+SEQ', '=VAL &a :x', '=ALI *a', '-SEQ', '-DOC']);
  AssertEvents('- &a !!int 1', ['+DOC', '+SEQ', '=VAL &a <tag:yaml.org,2002:int> :1', '-SEQ', '-DOC']);
  AssertEvents('&m' + LF + 'a: b', ['+DOC', '+MAP &m', '=VAL :a', '=VAL :b', '-MAP', '-DOC']);
  AssertEvents('a: &e' + LF + 'b: *e', ['+DOC', '+MAP', '=VAL :a', '=VAL &e :', '=VAL :b', '=ALI *e', '-MAP', '-DOC']);
end;

procedure TYAMLParserTestCase.Test98_UndefinedAliasRejected;
begin
  AssertParseError('- *a', 1);
  AssertParseError('a: &x 1' + LF + '---' + LF + 'b: *x', 3);
end;

procedure TYAMLParserTestCase.Test99_UndefinedTagHandleRejected;
begin
  AssertParseError('!e!x a', 1);
  AssertParseError('%TAG !e! tag:e,2000:' + LF + '--- a' + LF + '--- !e!x b', 3);
end;

procedure TYAMLParserTestCase.Test100_DirectiveErrors;
begin
  AssertParseError('%YAML 1.2' + LF + '%YAML 1.2' + LF + '---', 2);
  AssertParseError('%YAML 2.0' + LF + '---', 1);
  AssertParseError('%YAML 1.2' + LF);
  AssertParseError('%TAG !a! x:' + LF + '%TAG !a! y:' + LF + '---', 2);
  AssertEvents('%YAML 1.3' + LF + '--- a', ['+DOC ---', '=VAL :a', '-DOC']);
end;

procedure TYAMLParserTestCase.Test101_BareDocumentAfterExplicitEnd;
begin
  AssertEvents('a' + LF + '...' + LF + 'b',
    ['+DOC', '=VAL :a', '-DOC ...', '+DOC', '=VAL :b', '-DOC']);
end;

procedure TYAMLParserTestCase.Test102_DocumentBoundaryErrors;
begin
  AssertParseError('--- a' + LF + '... b', 2);
  AssertParseError('--- a: b', 1);
  AssertParseError('--- |' + LF + ' x' + LF + 'y: z', 3);
end;

procedure TYAMLParserTestCase.Test103_UnclosedAndMisplacedNodes;
begin
  AssertParseError('a: [b');
  AssertParseError('{a: b');
  AssertParseError('[a, b}');
  AssertParseError('a:' + LF + '  - b' + LF + ' c', 3);
  AssertParseError('- a' + LF + 'b: c', 2);
  AssertParseError('[- a]', 1);
  AssertParseError('&a *b', 1);
end;

procedure TYAMLParserTestCase.Test104_EventPositions;
var
  Parser: TYAMLParser;
  Event: TYAMLEvent;
begin
  Parser := TYAMLParser.Create('- a' + LF + '- b');
  try
    repeat
      Event := Parser.Next;
    until ((Event.Kind = yevScalar) and (Event.Value = 'b')) or (Event.Kind = yevStreamEnd);
    AssertEquals('Value', 'b', Event.Value);
    AssertEquals('Line', 2, Event.StartMark.Line);
    AssertEquals('Column', 3, Event.StartMark.Column);
    AssertTrue('Plain style', Event.Style = yssPlain);
  finally
    Parser.Free;
  end;
end;

procedure TYAMLParserTestCase.Test105_PeekDoesNotConsume;
var
  Parser: TYAMLParser;
begin
  Parser := TYAMLParser.Create('[x]');
  try
    AssertTrue('Stream start', Parser.Next.Kind = yevStreamStart);
    AssertTrue('Peek document', Parser.Peek.Kind = yevDocumentStart);
    AssertTrue('Peek again', Parser.Peek.Kind = yevDocumentStart);
    AssertTrue('Next document', Parser.Next.Kind = yevDocumentStart);
    AssertTrue('Flow sequence', Parser.Next.Flow);
    AssertEquals('x', Parser.Next.Value);
    AssertTrue('Sequence end', Parser.Next.Kind = yevSequenceEnd);
    AssertTrue('Document end', Parser.Next.Kind = yevDocumentEnd);
    AssertTrue('Stream end', Parser.Next.Kind = yevStreamEnd);
    AssertTrue('Stream end repeats', Parser.Next.Kind = yevStreamEnd);
  finally
    Parser.Free;
  end;
end;

{ An implicit key is only known at its ':', so the KEY token is inserted in
  front of everything queued since the key started. Deep keys make the queue
  grow while tokens with text sit in it. }
procedure TYAMLParserTestCase.Test181_KeysInsertedIntoLongTokenQueues;
var
  Depth, I: Integer;
  Key: string;
  Events: array of string;

  procedure Add(const AEvent: string);
  begin
    SetLength(Events, Length(Events) + 1);
    Events[High(Events)] := AEvent;
  end;

  procedure AddKey;
  var
    J: Integer;
  begin
    for J := 1 to Depth do
      Add('+SEQ []');
    Add('=VAL &k ''x');
    for J := 1 to Depth do
      Add('-SEQ');
  end;

begin
  for Depth := 1 to 60 do
  begin
    Key := '';
    for I := 1 to Depth do
      Key := Key + '[';
    Key := Key + '&k ''x''';
    for I := 1 to Depth do
      Key := Key + ']';

    { Block mapping with a flow key }
    Events := nil;
    Add('+DOC');
    Add('+MAP');
    AddKey;
    Add('=VAL "v');
    Add('-MAP');
    Add('-DOC');
    AssertEvents(Key + ': "v"', Events);

    { Single-pair mapping inside a flow sequence }
    Events := nil;
    Add('+DOC');
    Add('+SEQ []');
    Add('+MAP {}');
    AddKey;
    Add('=VAL :v');
    Add('-MAP');
    Add('=VAL :w');
    Add('-SEQ');
    Add('-DOC');
    AssertEvents('[' + Key + ': v, w]', Events);
  end;
end;

initialization
  RegisterTest(TYAMLParserTestCase);

end.
