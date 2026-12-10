unit TestCaseEmitter;

(* Writing tests: serializer, emitter, styles, layout, round trips *)

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, Classes, fpcunit, testregistry, YAML, YAML.Types, YAML.Parser, YAML.Emitter;

type
  TYAMLEmitterTestCase = class(TTestCase)
  private
    function Reformat(const AYAML: string): string; overload;
    function Reformat(const AYAML: string; const AOptions: TYAMLEmitOptions): string; overload;
    function WriteValue(AValue: TYAMLNode): string;
    procedure AssertWritesAs(const AExpected: string; AValue: TYAMLNode);
    procedure AssertRoundTrip(const AYAML: string);
    procedure AssertEmitError(const AEvents: array of TYAMLEvent; const AMessagePart: string);
  published
    procedure Test140_WriteDocument;
    procedure Test141_StringsThatLookLikeOtherTypesAreQuoted;
    procedure Test142_PlainWhenSafe;
    procedure Test143_DoubleQuotesForSpecialCharacters;
    procedure Test144_MultiLineTextAsLiteralBlock;
    procedure Test145_LongLinesFold;
    procedure Test146_IndentOptions;
    procedure Test147_PreserveStyleOff;
    procedure Test148_FlowCollections;
    procedure Test149_EmptyCollectionsAndNulls;
    procedure Test150_AnchorsAndAliases;
    procedure Test151_AliasErrors;
    procedure Test152_Tags;
    procedure Test153_DocumentMarkersAndDirectives;
    procedure Test154_ComplexKeys;
    procedure Test155_EventEmitter;
    procedure Test156_EventEmitterRejectsBadOrder;
    procedure Test157_InvalidTextRaises;
    procedure Test158_FilesAndStreams;
    procedure Test159_RoundTripKeepsStyles;
    procedure Test160_DeepNesting;
    procedure Test161_DocumentStreamOutputMatchesText;
    procedure Test162_EventSinkCommitsAtDocumentEnd;
    procedure Test163_EventSinkWriteFailure;
  end;

implementation

type
  TFailingOutput = class(TStringStream)
  public
    RejectWrites: Boolean;
    function Write(const Buffer; Count: Longint): Longint; override;
  end;

const
  LF = #10;

function TFailingOutput.Write(const Buffer; Count: Longint): Longint;
begin
  if RejectWrites then
    Exit(0);
  Result := inherited Write(Buffer, Count);
end;

function Scalar(const AValue: string; AKind: TYAMLScalarKind = yskString;
  AStyle: TYAMLScalarStyle = yssAny): TYAMLScalar;
begin
  Result := TYAMLScalar.Create(AValue, AKind, AStyle);
end;

function Event(AKind: TYAMLEventKind; const AValue: string = ''): TYAMLEvent;
begin
  Result := Default(TYAMLEvent);
  Result.Kind := AKind;
  Result.Value := AValue;
  Result.Implicit := True;
end;

function TYAMLEmitterTestCase.Reformat(const AYAML: string): string;
begin
  Result := Reformat(AYAML, DefaultYAMLEmitOptions);
end;

function TYAMLEmitterTestCase.Reformat(const AYAML: string; const AOptions: TYAMLEmitOptions): string;
var
  Stream: TYAMLStream;
begin
  Stream := ParseYAMLAll(AYAML);
  try
    Result := SerializeYAML(Stream, AOptions);
  finally
    Stream.Free;
  end;
end;

{ Writes "key: <value>" and returns the part after 'key: ', without the final line break }
function TYAMLEmitterTestCase.WriteValue(AValue: TYAMLNode): string;
var
  Mapping: TYAMLMapping;
begin
  Mapping := TYAMLMapping.Create;
  try
    Mapping.Add('key', AValue);
    Result := SerializeYAML(Mapping);
  finally
    Mapping.Free;
  end;
  AssertEquals('starts with the key', 'key:', Copy(Result, 1, 4));
  Result := Copy(Result, 5, Length(Result) - 5);
  if (Result <> '') and (Result[1] = ' ') then
    Delete(Result, 1, 1);
end;

{ The value must be written as AExpected and read back as the same kind and text }
procedure TYAMLEmitterTestCase.AssertWritesAs(const AExpected: string; AValue: TYAMLNode);
var
  Kind: TYAMLScalarKind;
  Value, Text: string;
  Doc: TYAMLDocument;
begin
  Kind := TYAMLScalar(AValue).ScalarKind;
  Value := TYAMLScalar(AValue).Value;
  Text := WriteValue(AValue);
  AssertEquals('Written form of "' + Value + '"', AExpected, Text);
  Doc := ParseYAML('key: ' + Text + LF);
  try
    AssertEquals('Kind read back for ' + Text, Ord(Kind), Ord(Doc.Root.AsMapping.Find('key').AsScalar.ScalarKind));
    AssertEquals('Value read back for ' + Text, Value, Doc.Root.AsMapping.Find('key').AsScalar.Value);
  finally
    Doc.Free;
  end;
end;

{ Text already in the emitter's own layout must come back unchanged }
procedure TYAMLEmitterTestCase.AssertRoundTrip(const AYAML: string);
begin
  AssertEquals('Round trip', AYAML, Reformat(AYAML));
  AssertEquals('Event round trip', AYAML, EmitYAMLEvents(ParseYAMLEvents(AYAML)));
end;

procedure TYAMLEmitterTestCase.AssertEmitError(const AEvents: array of TYAMLEvent;
  const AMessagePart: string);
begin
  try
    EmitYAMLEvents(AEvents);
    Fail('Expected EYAMLEmitterException containing: ' + AMessagePart);
  except
    on E: EYAMLEmitterException do
      AssertTrue('Message "' + E.Message + '" contains "' + AMessagePart + '"',
        Pos(AMessagePart, E.Message) > 0);
  end;
end;

procedure TYAMLEmitterTestCase.Test140_WriteDocument;
var
  Doc: TYAMLDocument;
  Server: TYAMLMapping;
begin
  Doc := ParseYAML(
    'server:' + LF +
    '  host: localhost  # comments are not kept' + LF +
    '  ports: [8080, 8081]' + LF);
  try
    Server := Doc.GetMapping(['server']);
    Server.Add('tls', Scalar('true', yskBoolean));
    Server.Add('name', Scalar('My App'));
    AssertEquals(
      'server:' + LF +
      '  host: localhost' + LF +
      '  ports: [8080, 8081]' + LF +
      '  tls: true' + LF +
      '  name: My App' + LF,
      SerializeYAML(Doc));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test141_StringsThatLookLikeOtherTypesAreQuoted;
begin
  AssertWritesAs('''true''', Scalar('true'));
  AssertWritesAs('''False''', Scalar('False'));
  AssertWritesAs('''8080''', Scalar('8080'));
  AssertWritesAs('''0x1F''', Scalar('0x1F'));
  AssertWritesAs('''1.5''', Scalar('1.5'));
  AssertWritesAs('''.inf''', Scalar('.inf'));
  AssertWritesAs('''null''', Scalar('null'));
  AssertWritesAs('''~''', Scalar('~'));
  AssertWritesAs('''''', Scalar(''));
  { Core schema: these are strings already }
  AssertWritesAs('yes', Scalar('yes'));
  AssertWritesAs('on', Scalar('on'));
  AssertWritesAs('1_000', Scalar('1_000'));
  { Other kinds stay plain }
  AssertWritesAs('true', Scalar('true', yskBoolean));
  AssertWritesAs('0x1F', Scalar('0x1F', yskInteger));
  AssertWritesAs('-.inf', Scalar('-.inf', yskFloat));
  AssertWritesAs('~', Scalar('~', yskNull));
  AssertWritesAs('', Scalar('', yskNull));
  { A kind the text does not show gets a tag; a quoted number is unquoted }
  AssertWritesAs('!!int 1_000', Scalar('1_000', yskInteger));
  AssertWritesAs('42', Scalar('42', yskInteger, yssDoubleQuoted));
end;

procedure TYAMLEmitterTestCase.Test142_PlainWhenSafe;
begin
  AssertWritesAs('hello world', Scalar('hello world'));
  AssertWritesAs('http://example.com/a?b=c#d', Scalar('http://example.com/a?b=c#d'));
  AssertWritesAs('it''s', Scalar('it''s'));
  AssertWritesAs('-x', Scalar('-x'));
  AssertWritesAs('a:b', Scalar('a:b'));
  AssertWritesAs('a-b [c] {d}, e', Scalar('a-b [c] {d}, e'));
  AssertWritesAs('caf' + #$C3#$A9 + ' ' + #$E2#$9C#$93, Scalar('caf' + #$C3#$A9 + ' ' + #$E2#$9C#$93));
  { Indicators and white space at the ends need quotes }
  AssertWritesAs('''a: b''', Scalar('a: b'));
  AssertWritesAs('''a #b''', Scalar('a #b'));
  AssertWritesAs('''#a''', Scalar('#a'));
  AssertWritesAs('''- a''', Scalar('- a'));
  AssertWritesAs('''? a''', Scalar('? a'));
  AssertWritesAs('''a:''', Scalar('a:'));
  AssertWritesAs(''' lead''', Scalar(' lead'));
  AssertWritesAs('''trail ''', Scalar('trail '));
  AssertWritesAs('''@x''', Scalar('@x'));
  AssertWritesAs('''*x''', Scalar('*x'));
  AssertWritesAs('''&x''', Scalar('&x'));
  AssertWritesAs('''!x''', Scalar('!x'));
  AssertWritesAs('''%x''', Scalar('%x'));
  { '---' is only a marker at the start of a line }
  AssertWritesAs('---', Scalar('---'));
  AssertEquals('''---''' + LF, Reformat('''---'''));
  AssertEquals('---: a' + LF + '''--- b'': c' + LF, Reformat('---: a' + LF + '''--- b'': c'));
  AssertWritesAs('''"q"''', Scalar('"q"'));
  AssertWritesAs('''it''''s: x''', Scalar('it''s: x'));
end;

procedure TYAMLEmitterTestCase.Test143_DoubleQuotesForSpecialCharacters;
begin
  AssertWritesAs('"bell\a"', Scalar('bell' + #7));
  AssertWritesAs('"nul\0"', Scalar('nul' + #0));
  AssertWritesAs('"esc\e"', Scalar('esc' + #27));
  AssertWritesAs('"del\x7F"', Scalar('del' + #127));
  AssertWritesAs('"cr\r"', Scalar('cr' + #13));
  AssertWritesAs('"\tx"', Scalar(#9 + 'x'));
  AssertWritesAs('"nel\N"', Scalar('nel' + #$C2#$85));
  AssertWritesAs('"ls\L ps\P"', Scalar('ls' + #$E2#$80#$A8 + ' ps' + #$E2#$80#$A9));
  AssertWritesAs('"bom\uFEFF"', Scalar('bom' + #$EF#$BB#$BF));
  AssertWritesAs('"c1\x9B"', Scalar('c1' + #$C2#$9B));
  AssertWritesAs('"\\ \"x\" '' \e"', Scalar('\ "x" '' ' + #27));
  { A tab is escaped, unless a style that shows it raw is asked for }
  AssertWritesAs('"a\tb"', Scalar('a' + #9 + 'b'));
  AssertWritesAs('a' + #9 + 'b', Scalar('a' + #9 + 'b', yskString, yssPlain));
end;

procedure TYAMLEmitterTestCase.Test144_MultiLineTextAsLiteralBlock;
begin
  AssertWritesAs('|' + LF + '  line one' + LF + '  line two', Scalar('line one' + LF + 'line two' + LF));
  AssertWritesAs('|-' + LF + '  no final' + LF + '  break', Scalar('no final' + LF + 'break'));
  AssertWritesAs('|+' + LF + '  kept' + LF, Scalar('kept' + LF + LF));
  AssertWritesAs('|2' + LF + '   indented' + LF + '  first', Scalar(' indented' + LF + 'first' + LF));
  AssertWritesAs('|2-' + LF + LF + '  after an empty line', Scalar(LF + 'after an empty line'));
  { Trailing spaces on a line would be invisible: double quotes instead }
  AssertWritesAs('"a \nb"', Scalar('a ' + LF + 'b'));
  { In a flow collection and in keys a block cannot be used }
  AssertEquals('[a, "b\nc"]' + LF, Reformat('[a, "b\nc"]'));
  AssertEquals('"a\nb": c' + LF, Reformat('"a\nb": c'));
end;

procedure TYAMLEmitterTestCase.Test145_LongLinesFold;
var
  Words, Text: string;
  Options: TYAMLEmitOptions;
  Doc: TYAMLDocument;
  Lines: TStringList;
  I: Integer;
begin
  Words := 'Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod ' +
    'tempor incididunt ut labore et dolore magna aliqua Ut enim ad minim veniam';
  Text := WriteValue(Scalar(Words));
  Lines := TStringList.Create;
  try
    Lines.Text := 'key: ' + Text;
    AssertEquals('Folded into two lines', 2, Lines.Count);
    for I := 0 to Lines.Count - 1 do
      AssertTrue('Line within 80 columns: ' + Lines[I], Length(Lines[I]) <= 80);
    AssertEquals('Continuation indented', '  ', Copy(Lines[1], 1, 2));
  finally
    Lines.Free;
  end;
  Doc := ParseYAML('key: ' + Text);
  try
    AssertEquals('Folding keeps the value', Words, Doc.GetString(['key']));
  finally
    Doc.Free;
  end;

  { Quoted text folds too, and keeps double spaces }
  Text := Reformat('key: "' + Words + '  end"');
  Doc := ParseYAML(Text);
  try
    AssertTrue('Folded: ' + Text, Pos(LF + '  ', Text) > 0);
    AssertEquals('Double-quoted value kept', Words + '  end', Doc.GetString(['key']));
  finally
    Doc.Free;
  end;

  Options := DefaultYAMLEmitOptions;
  Options.LineWidth := 0;
  AssertEquals('LineWidth 0 never folds', 'key: ' + Words + LF, Reformat('key: ' + Words, Options));
end;

procedure TYAMLEmitterTestCase.Test146_IndentOptions;
const
  Source =
    'a:' + LF +
    '  b:' + LF +
    '    - x' + LF +
    '    - k: v' + LF +
    '      l: w' + LF +
    '    - - y' + LF +
    '      - z' + LF +
    '  text: |' + LF +
    '    line' + LF;
var
  Options: TYAMLEmitOptions;
begin
  AssertRoundTrip(Source);

  Options := DefaultYAMLEmitOptions;
  Options.IndentSequences := False;
  AssertEquals('Sequences at the key''s column',
    'a:' + LF +
    '  b:' + LF +
    '  - x' + LF +
    '  - k: v' + LF +
    '    l: w' + LF +
    '  - - y' + LF +
    '    - z' + LF +
    '  text: |' + LF +
    '    line' + LF,
    Reformat(Source, Options));

  Options := DefaultYAMLEmitOptions;
  Options.Indent := 4;
  AssertEquals('Indent 4',
    'a:' + LF +
    '    b:' + LF +
    '        - x' + LF +
    '        - k: v' + LF +
    '          l: w' + LF +
    '        - - y' + LF +
    '          - z' + LF +
    '    text: |' + LF +
    '        line' + LF,
    Reformat(Source, Options));
end;

procedure TYAMLEmitterTestCase.Test147_PreserveStyleOff;
var
  Options: TYAMLEmitOptions;
begin
  Options := DefaultYAMLEmitOptions;
  Options.PreserveStyle := False;
  AssertEquals(
    'name: My App' + LF +
    'port: ''8080''' + LF +
    'tags:' + LF +
    '  - web' + LF +
    '  - api' + LF +
    'env:' + LF +
    '  debug: true' + LF +
    'empty: []' + LF +
    'note: |' + LF +
    '  folded' + LF +
    '  text' + LF,
    Reformat(
      'name: "My App"' + LF +
      'port: "8080"' + LF +
      'tags: [web, api]' + LF +
      'env: {debug: true}' + LF +
      'empty: []' + LF +
      'note: >' + LF +
      '  folded' + LF +
      LF +
      '  text' + LF, Options));
end;

procedure TYAMLEmitterTestCase.Test148_FlowCollections;
var
  Source, Text: string;
  I: Integer;
  Lines: TStringList;
begin
  AssertRoundTrip('{name: x, list: [1, 2, {a: b}], "quoted": ''single''}' + LF);
  AssertRoundTrip('- [a, b]' + LF + '- {k: v}' + LF);
  AssertRoundTrip('[a:b, ?x, -y, {: empty key}, {k:}]' + LF);

  { Long flow collections wrap after a comma }
  Source := 'numbers: [';
  for I := 1 to 40 do
  begin
    if I > 1 then
      Source := Source + ', ';
    Source := Source + IntToStr(1000 + I);
  end;
  Source := Source + ']';
  Text := Reformat(Source);
  Lines := TStringList.Create;
  try
    Lines.Text := Text;
    AssertTrue('Wrapped: ' + Text, Lines.Count > 1);
    for I := 0 to Lines.Count - 1 do
      AssertTrue('Line within 80 columns: ' + Lines[I], Length(Lines[I]) <= 80);
  finally
    Lines.Free;
  end;
  AssertEquals('Wrapped text reads the same', Reformat(Source), Reformat(Text));
end;

procedure TYAMLEmitterTestCase.Test149_EmptyCollectionsAndNulls;
var
  Sequence: TYAMLSequence;
begin
  AssertRoundTrip(
    'empty map: {}' + LF +
    'empty list: []' + LF +
    'null value:' + LF +
    'tilde: ~' + LF +
    'list:' + LF +
    '  -' + LF +
    '  - !!str' + LF +
    '  - &a' + LF +
    ': empty key' + LF);

  { An empty null item in a flow sequence is written as null }
  Sequence := TYAMLSequence.Create;
  try
    Sequence.Flow := True;
    Sequence.Add(Scalar('a'));
    Sequence.Add(Scalar('', yskNull));
    AssertEquals('[a, null]' + LF, SerializeYAML(Sequence));
  finally
    Sequence.Free;
  end;

  { An empty document still has a marker }
  AssertEquals('---' + LF, Reformat('---' + LF));
end;

procedure TYAMLEmitterTestCase.Test150_AnchorsAndAliases;
var
  Doc: TYAMLDocument;
  Root: TYAMLMapping;
  Shared: TYAMLMapping;
begin
  AssertRoundTrip(
    'base: &base' + LF +
    '  a: 1' + LF +
    'copy: *base' + LF +
    'list: &list [x, *list]' + LF +
    '*base : alias as a key' + LF +
    '&k key: &v value' + LF);

  { Built by hand }
  Doc := TYAMLDocument.Create(TYAMLMapping.Create);
  try
    Root := Doc.Root.AsMapping;
    Shared := TYAMLMapping.Create;
    Shared.Anchor := 'defaults';
    Shared.Add('retries', Scalar('3', yskInteger));
    Root.Add('defaults', Shared);
    Root.Add('service', TYAMLAlias.Create('defaults', Shared));
    AssertEquals(
      'defaults: &defaults' + LF +
      '  retries: 3' + LF +
      'service: *defaults' + LF,
      SerializeYAML(Doc));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test151_AliasErrors;
var
  Root: TYAMLSequence;
  First, Second: TYAMLScalar;
begin
  { An alias before its anchor }
  Root := TYAMLSequence.Create;
  try
    First := Scalar('x');
    First.Anchor := 'a';
    Root.Add(TYAMLAlias.Create('a', First));
    Root.Add(First);
    try
      SerializeYAML(Root);
      Fail('Expected EYAMLEmitterException');
    except
      on E: EYAMLEmitterException do
        AssertTrue(E.Message, Pos('alias *a', E.Message) > 0);
    end;
  finally
    Root.Free;
  end;

  { An alias to a node whose anchor name was reused since }
  Root := TYAMLSequence.Create;
  try
    First := Scalar('one');
    First.Anchor := 'a';
    Second := Scalar('two');
    Second.Anchor := 'a';
    Root.Add(First);
    Root.Add(Second);
    Root.Add(TYAMLAlias.Create('a', First));
    try
      SerializeYAML(Root);
      Fail('Expected EYAMLEmitterException');
    except
      on E: EYAMLEmitterException do
        AssertTrue(E.Message, Pos('does not point at', E.Message) > 0);
    end;
  finally
    Root.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test152_Tags;
var
  Value: TYAMLScalar;
begin
  AssertRoundTrip(
    'str: !!str 123' + LF +
    'local: !point {x: 1}' + LF +
    'non-specific: ! text' + LF +
    'verbatim: !<tag:example.com,2000:thing> v' + LF);
  AssertRoundTrip(
    '%TAG !e! tag:example.com,2000:app/' + LF +
    '---' + LF +
    'a: !e!foo bar' + LF +
    'b: !<tag:other.org,2002:x> y' + LF);
  { Characters a tag cannot hold are %-escaped }
  Value := Scalar('v');
  Value.Tag := '!a!b c';
  AssertEquals('!a%21b%20c v', WriteValue(Value));
  AssertEquals('!a%21b%20c v' + LF, Reformat('!a%21b%20c v'));
end;

procedure TYAMLEmitterTestCase.Test153_DocumentMarkersAndDirectives;
var
  Stream: TYAMLStream;
begin
  AssertRoundTrip('a: 1' + LF + '---' + LF + 'b: 2' + LF);
  AssertRoundTrip('--- first' + LF + '...' + LF + '--- second' + LF);
  AssertRoundTrip('%YAML 1.2' + LF + '---' + LF + 'a: 1' + LF + '...' + LF);
  AssertRoundTrip('--- |' + LF + '  text' + LF);
  AssertRoundTrip('--- [a, b]' + LF);

  { Documents built by hand: later ones get '---' }
  Stream := TYAMLStream.Create;
  try
    Stream.Add(TYAMLDocument.Create(Scalar('one')));
    Stream.Add(TYAMLDocument.Create(Scalar('two')));
    Stream.Add(TYAMLDocument.Create(nil));
    AssertEquals('one' + LF + '--- two' + LF + '---' + LF, SerializeYAML(Stream));
  finally
    Stream.Free;
  end;
  Stream := TYAMLStream.Create;
  try
    AssertEquals('Empty stream', '', SerializeYAML(Stream));
  finally
    Stream.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test154_ComplexKeys;
var
  Mapping: TYAMLMapping;
  LongKey: string;
  Doc: TYAMLDocument;
begin
  AssertRoundTrip(
    '? - a' + LF +
    '  - b' + LF +
    ': - c' + LF +
    '? x: y' + LF +
    ': z' + LF +
    '? |' + LF +
    '  block key' + LF +
    ': v' + LF +
    '[flow, key]: v' + LF);

  { Keys over 1024 characters cannot be simple }
  LongKey := StringOfChar('k', 1100);
  Mapping := TYAMLMapping.Create;
  try
    Mapping.Add(LongKey, Scalar('v'));
    AssertEquals('? ' + LongKey + LF + ': v' + LF, SerializeYAML(Mapping));
    Doc := ParseYAML(SerializeYAML(Mapping));
    try
      AssertEquals('v', Doc.GetString([LongKey]));
    finally
      Doc.Free;
    end;
  finally
    Mapping.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test155_EventEmitter;
var
  Emitter: TYAMLEmitter;
  Start, Item: TYAMLEvent;
begin
  Emitter := TYAMLEmitter.Create;
  try
    Emitter.Emit(Event(yevStreamStart));
    Emitter.Emit(Event(yevDocumentStart));
    Start := Event(yevSequenceStart);
    Start.Anchor := 'list';
    Emitter.Emit(Start);
    Emitter.Emit(Event(yevScalar, 'plain'));
    Item := Event(yevScalar, 'quoted');
    Item.Style := yssDoubleQuoted;
    Emitter.Emit(Item);
    Item := Event(yevAlias);
    Item.Anchor := 'list';
    Emitter.Emit(Item);
    Emitter.Emit(Event(yevSequenceEnd));
    AssertEquals('Nothing written before DOCUMENT-END', '', Emitter.Text);
    Emitter.Emit(Event(yevDocumentEnd));
    Emitter.Emit(Event(yevStreamEnd));
    AssertEquals('&list' + LF + '- plain' + LF + '- "quoted"' + LF + '- *list' + LF, Emitter.Text);
  finally
    Emitter.Free;
  end;

  { Events straight from the parser }
  AssertEquals('a: [1, 2]' + LF, EmitYAMLEvents(ParseYAMLEvents('a:   [ 1,2 ]  # c')));
end;

procedure TYAMLEmitterTestCase.Test156_EventEmitterRejectsBadOrder;
var
  Mapping: TYAMLEvent;
begin
  AssertEmitError([Event(yevDocumentStart)], 'expected STREAM-START');
  AssertEmitError([Event(yevStreamStart), Event(yevScalar, 'x')], 'expected DOCUMENT-START');
  AssertEmitError([Event(yevStreamStart), Event(yevDocumentStart), Event(yevDocumentEnd)],
    'root node');
  AssertEmitError([Event(yevStreamStart), Event(yevDocumentStart), Event(yevScalar, 'a'),
    Event(yevScalar, 'b')], 'one root node');
  AssertEmitError([Event(yevStreamStart), Event(yevDocumentStart), Event(yevSequenceStart),
    Event(yevMappingEnd)], 'unexpected MAPPING-END');
  Mapping := Event(yevMappingStart);
  AssertEmitError([Event(yevStreamStart), Event(yevDocumentStart), Mapping,
    Event(yevScalar, 'key'), Event(yevMappingEnd)], 'value for the last mapping key');
  AssertEmitError([Event(yevStreamStart), Event(yevDocumentStart), Event(yevSequenceStart),
    Event(yevDocumentEnd)], 'open collection');
  AssertEmitError([Event(yevStreamStart), Event(yevStreamEnd), Event(yevStreamStart)],
    'after STREAM-END');
end;

procedure TYAMLEmitterTestCase.Test157_InvalidTextRaises;
var
  Value: TYAMLScalar;
begin
  Value := Scalar('bad ' + #$FF + ' byte');
  try
    WriteValue(Value);
    Fail('Expected EYAMLEmitterException for invalid UTF-8');
  except
    on E: EYAMLEmitterException do
      AssertTrue(E.Message, Pos('invalid UTF-8', E.Message) > 0);
  end;

  Value := Scalar('x');
  Value.Anchor := 'has space';
  try
    WriteValue(Value);
    Fail('Expected EYAMLEmitterException for an invalid anchor');
  except
    on E: EYAMLEmitterException do
      AssertTrue(E.Message, Pos('has space', E.Message) > 0);
  end;
end;

procedure TYAMLEmitterTestCase.Test158_FilesAndStreams;
var
  Doc, Back: TYAMLDocument;
  FileName: string;
  Memory: TMemoryStream;
  Text: string;
begin
  FileName := IncludeTrailingPathDelimiter(GetTempDir) + 'yaml-fp-emit-test.yaml';
  Doc := ParseYAML('name: caf' + #$C3#$A9 + LF + 'list: [1, 2]' + LF);
  try
    AssertTrue('File written', SerializeYAMLToFile(Doc, FileName));
    Back := ParseYAMLFromFile(FileName);
    try
      AssertEquals('caf' + #$C3#$A9, Back.GetString(['name']));
      AssertEquals(2, Back.GetInteger(['list', 1]));
    finally
      Back.Free;
    end;
    DeleteFile(FileName);
    AssertFalse('Unwritable path', SerializeYAMLToFile(Doc,
      IncludeTrailingPathDelimiter(GetTempDir) + 'no-such-dir' + PathDelim + 'x.yaml'));

    Memory := TMemoryStream.Create;
    try
      Text := '#';
      Memory.WriteBuffer(Text[1], 1);
      SerializeYAMLToStream(Doc, Memory);
      SetLength(Text, Memory.Size);
      Memory.Position := 0;
      Memory.ReadBuffer(Text[1], Memory.Size);
      AssertEquals('#name: caf' + #$C3#$A9 + LF + 'list: [1, 2]' + LF, Text);
    finally
      Memory.Free;
    end;
  finally
    Doc.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test159_RoundTripKeepsStyles;
begin
  AssertRoundTrip(
    'plain: text' + LF +
    'single: ''text''' + LF +
    'double: "text\twith\ttabs"' + LF +
    'literal: |' + LF +
    '  line 1' + LF +
    '  line 2' + LF +
    'folded: >-' + LF +
    '  folded text' + LF +
    'block:' + LF +
    '  - a' + LF +
    'flow: [a, {b: c}]' + LF +
    'multi-line plain: first' + LF +
    LF +
    '  second' + LF);
end;

procedure TYAMLEmitterTestCase.Test160_DeepNesting;
var
  Source, Text: string;
  I: Integer;
  Doc: TYAMLDocument;
begin
  Source := StringOfChar('[', 500) + 'x' + StringOfChar(']', 500);
  Text := Reformat(Source);
  AssertEquals(Source + LF, Text);
  Source := '';
  for I := 0 to 199 do
    Source := Source + StringOfChar(' ', 2 * I) + 'k' + IntToStr(I) + ':' + LF;
  Source := Source + StringOfChar(' ', 400) + 'leaf: v' + LF;
  Doc := ParseYAML(Source);
  try
    AssertEquals(Source, SerializeYAML(Doc));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test161_DocumentStreamOutputMatchesText;
var
  Docs: TYAMLStream;
  Output: TStringStream;
  Options: TYAMLEmitOptions;
begin
  Docs := ParseYAMLAll('first: [1, 2]' + LF + '---' + LF + 'empty:' + LF);
  Output := TStringStream.Create('prefix:');
  try
    Output.Position := Output.Size;
    SerializeYAMLAllToStream(Docs, Output);
    AssertEquals('prefix:' + SerializeYAML(Docs), Output.DataString);
    Output.Size := 0;
    Output.Position := 0;
    Options := DefaultYAMLEmitOptions;
    Options.PreserveStyle := False;
    SerializeYAMLAllToStream(Docs, Output, Options);
    AssertEquals(SerializeYAML(Docs, Options), Output.DataString);
  finally
    Output.Free;
    Docs.Free;
  end;
  Docs := TYAMLStream.Create;
  Output := TStringStream.Create('');
  try
    SerializeYAMLAllToStream(Docs, Output);
    AssertEquals('', Output.DataString);
  finally
    Output.Free;
    Docs.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test162_EventSinkCommitsAtDocumentEnd;
var
  Output: TStringStream;
  Emitter: TYAMLEmitter;
begin
  Output := TStringStream.Create('');
  try
    Emitter := TYAMLEmitter.Create(Output, DefaultYAMLEmitOptions);
    try
      Emitter.Emit(Event(yevStreamStart));
      Emitter.Emit(Event(yevDocumentStart));
      Emitter.Emit(Event(yevScalar, 'first'));
      AssertEquals('', Output.DataString);
      Emitter.Emit(Event(yevDocumentEnd));
      AssertEquals('first' + LF, Output.DataString);
      AssertEquals('', Emitter.Text);
      Emitter.Emit(Event(yevDocumentStart));
      try
        Emitter.Emit(Event(yevDocumentEnd));
        Fail('expected an error for a missing root');
      except
        on EYAMLEmitterException do ;
      end;
    finally
      Emitter.Free;
    end;
    AssertEquals('first' + LF, Output.DataString);
  finally
    Output.Free;
  end;
end;

procedure TYAMLEmitterTestCase.Test163_EventSinkWriteFailure;
var
  Output: TFailingOutput;
  Emitter: TYAMLEmitter;
begin
  Output := TFailingOutput.Create('');
  try
    Emitter := TYAMLEmitter.Create(Output, DefaultYAMLEmitOptions);
    try
      Emitter.Emit(Event(yevStreamStart));
      Emitter.Emit(Event(yevDocumentStart));
      Emitter.Emit(Event(yevScalar, 'first'));
      Emitter.Emit(Event(yevDocumentEnd));
      Output.RejectWrites := True;
      Emitter.Emit(Event(yevDocumentStart));
      Emitter.Emit(Event(yevScalar, 'second'));
      try
        Emitter.Emit(Event(yevDocumentEnd));
        Fail('expected the sink write error');
      except
        on EWriteError do ;
      end;
      try
        Emitter.Emit(Event(yevStreamEnd));
        Fail('expected a failed emitter to reject further events');
      except
        on EYAMLEmitterException do ;
      end;
      AssertEquals('first' + LF, Output.DataString);
    finally
      Emitter.Free;
    end;
  finally
    Output.Free;
  end;
end;

initialization
  RegisterTest(TYAMLEmitterTestCase);

end.
