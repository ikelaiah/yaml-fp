unit TestCaseUsability;

(* Usability tests: builders, float text, TryGet lookups, merge keys,
   error snippets, timestamps *)

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, Classes, Math, fpcunit, testregistry, YAML, YAML.Types, YAML.Resolver;

type
  TYAMLUsabilityTestCase = class(TTestCase)
  private
    procedure AssertBuildError(const AMessagePart: string; ABuild: Integer);
  published
    procedure Test161_Builders;
    procedure Test162_BuiltStringsKeepTheirMeaning;
    procedure Test163_BuilderErrorsFreeTheirNodes;
    procedure Test164_FloatText;
    procedure Test165_FloatTextRoundTrips;
    procedure Test166_TryGet;
    procedure Test167_MergeKeys;
    procedure Test168_MergeKeyEdgeCases;
    procedure Test169_ErrorSnippets;
    procedure Test170_SnippetLayout;
    procedure Test171_Timestamps;
    procedure Test172_TimestampLookups;
  end;

implementation

const
  LF = #10;

procedure TYAMLUsabilityTestCase.Test161_Builders;
var
  Doc: TYAMLDocument;
  Text: string;
begin
  Doc := TYAMLDocument.Create(YAMLMapping([
    'name', 'app',
    'port', 8080,
    'ratio', 0.5,
    'debug', True,
    'tags', YAMLSequence(['web', 'api']),
    'owner', nil,
    'limits', YAMLMapping(['cpu', YAMLFloat(1.5), 'memory', YAMLInteger(512)])]));
  try
    Text := SerializeYAML(Doc);
    AssertEquals(
      'name: app' + LF +
      'port: 8080' + LF +
      'ratio: 0.5' + LF +
      'debug: true' + LF +
      'tags:' + LF +
      '  - web' + LF +
      '  - api' + LF +
      'owner: null' + LF +
      'limits:' + LF +
      '  cpu: 1.5' + LF +
      '  memory: 512' + LF, Text);
  finally
    Doc.Free;
  end;

  { What was built reads back with the same types }
  Doc := ParseYAML(Text);
  try
    AssertEquals(8080, Doc.GetInteger(['port']));
    AssertEquals(0.5, Doc.GetFloat(['ratio']), 0);
    AssertTrue(Doc.GetBoolean(['debug']));
    AssertEquals('api', Doc.GetString(['tags', 1]));
    AssertTrue(Doc.FindPath(['owner']).IsNull);
    AssertEquals(512, Doc.GetInteger(['limits', 'memory']));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLUsabilityTestCase.Test162_BuiltStringsKeepTheirMeaning;
var
  Node: TYAMLNode;
begin
  Node := YAMLSequence(['true', '8080', '', 'null', '1.5', 'a: b', 'plain text', YAMLString('~')]);
  try
    AssertEquals(
      '- ''true''' + LF +
      '- ''8080''' + LF +
      '- ''''' + LF +
      '- ''null''' + LF +
      '- ''1.5''' + LF +
      '- ''a: b''' + LF +
      '- plain text' + LF +
      '- ''~''' + LF, SerializeYAML(Node));
  finally
    Node.Free;
  end;

  { Special floats, Int64 limits and booleans }
  Node := YAMLSequence([YAMLFloat(Infinity), YAMLFloat(NegInfinity), YAMLFloat(NaN),
    YAMLInteger(Low(Int64)), YAMLBoolean(False)]);
  try
    AssertEquals('- .inf' + LF + '- -.inf' + LF + '- .nan' + LF +
      '- -9223372036854775808' + LF + '- false' + LF, SerializeYAML(Node));
  finally
    Node.Free;
  end;
end;

procedure TYAMLUsabilityTestCase.AssertBuildError(const AMessagePart: string; ABuild: Integer);
var
  Node: TYAMLNode;
  Other: TStringList;
begin
  Node := nil;
  Other := TStringList.Create;
  try
    try
      case ABuild of
        0: Node := YAMLMapping(['a', YAMLString('x'), 'b']);
        1: Node := YAMLMapping(['a', 1, 'a', YAMLSequence([1, 2])]);
        2: Node := YAMLSequence([YAMLString('x'), Other, YAMLNull]);
        3: Node := YAMLMapping([YAMLString('k'), Pointer(Other), 'v', YAMLNull]);
      end;
      Fail('expected EYAMLException containing "' + AMessagePart + '"');
    except
      on E: EYAMLException do
        AssertTrue(E.Message, Pos(AMessagePart, E.Message) > 0);
    end;
  finally
    Node.Free;
    Other.Free;
  end;
end;

procedure TYAMLUsabilityTestCase.Test163_BuilderErrorsFreeTheirNodes;
begin
  { heaptrc checks that the nodes passed in are freed }
  AssertBuildError('needs a value for every key; found 3 arguments', 0);
  AssertBuildError('duplicate mapping key "a"', 1);
  AssertBuildError('argument 1: a TStringList is not a YAML node', 2);
  AssertBuildError('argument 1: a pointer cannot become a YAML value', 3);
end;

procedure TYAMLUsabilityTestCase.Test164_FloatText;
var
  Value: Double;
begin
  AssertEquals('100.0', YAMLFloatToText(100));
  AssertEquals('0.1', YAMLFloatToText(0.1));
  AssertEquals('-2.5', YAMLFloatToText(-2.5));
  AssertEquals('123.456', YAMLFloatToText(123.456));
  AssertEquals('0.0001', YAMLFloatToText(0.0001));
  AssertEquals('1e-05', YAMLFloatToText(0.00001));
  AssertEquals('1.5e-07', YAMLFloatToText(1.5e-7));
  AssertEquals('1000000000000000.0', YAMLFloatToText(1e15));
  AssertEquals('1e+16', YAMLFloatToText(1e16));
  AssertEquals('1.5e+20', YAMLFloatToText(1.5e20));
  AssertEquals('0.3333333333333333', YAMLFloatToText(1 / 3));
  AssertEquals('5e-324', YAMLFloatToText(5e-324));
  AssertEquals('1.7976931348623157e+308', YAMLFloatToText(MaxDouble));
  AssertEquals('0.0', YAMLFloatToText(0));
  AssertEquals('-0.0', YAMLFloatToText(-0.0));
  AssertEquals('.inf', YAMLFloatToText(Infinity));
  AssertEquals('-.inf', YAMLFloatToText(NegInfinity));
  AssertEquals('.nan', YAMLFloatToText(NaN));
  { Out of range text reads as infinity or zero, on x87 targets too }
  AssertTrue(YAMLTextToFloat('1e999', Value));
  AssertEquals('.inf', YAMLFloatToText(Value));
  AssertTrue(YAMLTextToFloat('-1e999', Value));
  AssertEquals('-.inf', YAMLFloatToText(Value));
  AssertTrue(YAMLTextToFloat('1e-999', Value));
  AssertEquals('0.0', YAMLFloatToText(Value));
end;

procedure TYAMLUsabilityTestCase.Test165_FloatTextRoundTrips;
var
  I: Integer;
  Bits: QWord;
  Value, Back: Double;
  Text: string;
  Kind: TYAMLScalarKind;
begin
  RandSeed := 20261210;
  for I := 1 to 20000 do
  begin
    Bits := (QWord(Random($7FFFFFFF)) shl 33) xor (QWord(Random($7FFFFFFF)) shl 2) xor QWord(Random(4));
    Value := PDouble(@Bits)^;
    if IsNan(Value) or IsInfinite(Value) then
      Continue;
    Text := YAMLFloatToText(Value);
    AssertTrue(Text + ' reads back', YAMLTextToFloat(Text, Back));
    AssertTrue(Text + ' reads back exactly', (Back = Value) and (Sign(Back) = Sign(Value)));
    AssertTrue(Text + ' is a Core float', ResolveYAMLScalar(Text, yssPlain, '', ysCore, Kind) and (Kind = yskFloat));
    AssertTrue(Text + ' is a JSON float', ResolveYAMLScalar(Text, yssPlain, '', ysJSON, Kind) and (Kind = yskFloat));
  end;
end;

procedure TYAMLUsabilityTestCase.Test166_TryGet;
var
  Doc: TYAMLDocument;
  S: string;
  I: Int64;
  F: Double;
  B: Boolean;
begin
  Doc := ParseYAML('name: app' + LF + 'port: 8080' + LF + 'ratio: 0.5' + LF + 'debug: true' + LF +
    'owner: ~' + LF + 'tags: [a, b]' + LF + 'big: 99999999999999999999' + LF);
  try
    AssertTrue(Doc.TryGetString(['name'], S));
    AssertEquals('app', S);
    AssertTrue('numbers have text', Doc.TryGetString(['port'], S));
    AssertEquals('8080', S);
    AssertTrue(Doc.TryGetString(['tags', 1], S));
    AssertEquals('b', S);
    AssertFalse('missing', Doc.TryGetString(['nope'], S));
    AssertEquals('', S);
    AssertFalse('null', Doc.TryGetString(['owner'], S));
    AssertFalse('collection', Doc.TryGetString(['tags'], S));

    AssertTrue(Doc.TryGetInteger(['port'], I));
    AssertEquals(8080, I);
    AssertFalse('string', Doc.TryGetInteger(['name'], I));
    AssertEquals(0, I);
    AssertFalse('float', Doc.TryGetInteger(['ratio'], I));
    AssertFalse('out of range', Doc.TryGetInteger(['big'], I));

    AssertTrue(Doc.TryGetFloat(['ratio'], F));
    AssertEquals(0.5, F, 0);
    AssertTrue('integers widen', Doc.TryGetFloat(['port'], F));
    AssertEquals(8080, F, 0);
    AssertTrue('big integers widen', Doc.TryGetFloat(['big'], F));
    AssertEquals(1e20, F, 1e5);
    AssertFalse(Doc.TryGetFloat(['debug'], F));

    AssertTrue(Doc.TryGetBoolean(['debug'], B));
    AssertTrue(B);
    AssertFalse(Doc.TryGetBoolean(['name'], B));
    AssertFalse(B);

    { On nodes too }
    AssertTrue(Doc.GetSequence(['tags']).TryGetString([0], S));
    AssertEquals('a', S);
  finally
    Doc.Free;
  end;

  Doc := TYAMLDocument.Create;
  try
    AssertFalse('no root', Doc.TryGetString([], S));
    AssertFalse(Doc.TryGetInteger(['a'], I));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLUsabilityTestCase.Test167_MergeKeys;
const
  Compose =
    'x-base: &base' + LF +
    '  image: app:1.0' + LF +
    '  restart: always' + LF +
    'x-logging: &logging' + LF +
    '  logging: json' + LF +
    '  restart: on-failure' + LF +
    'services:' + LF +
    '  web:' + LF +
    '    <<: *base' + LF +
    '    restart: never' + LF +
    '  worker:' + LF +
    '    <<: [*logging, *base]' + LF;
var
  Doc: TYAMLDocument;
  Options: TYAMLParseOptions;
begin
  Doc := ParseYAML(Compose);
  try
    AssertEquals('merged in', 'app:1.0', Doc.GetString(['services', 'web', 'image']));
    AssertEquals('own keys win', 'never', Doc.GetString(['services', 'web', 'restart']));
    AssertEquals('earlier mappings win', 'on-failure', Doc.GetString(['services', 'worker', 'restart']));
    AssertEquals('app:1.0', Doc.GetString(['services', 'worker', 'image']));
    AssertEquals('json', Doc.GetString(['services', 'worker', 'logging']));
    AssertTrue(Doc.GetMapping(['services', 'web']).Contains('image'));
    AssertFalse(Doc.GetMapping(['services', 'web']).Contains('logging'));
    AssertEquals('the tree keeps << as written', 2, Doc.GetMapping(['services', 'web']).Count);
    AssertEquals('<<', Doc.GetMapping(['services', 'web']).KeyText[0]);
    AssertEquals('writing keeps << as written', Compose, SerializeYAML(Doc));
  finally
    Doc.Free;
  end;

  Options := DefaultYAMLParseOptions;
  Options.MergeKeys := False;
  Doc := ParseYAML(Compose, Options);
  try
    AssertNull('MergeKeys off', Doc.FindPath(['services', 'web', 'image']));
    AssertEquals('never', Doc.GetString(['services', 'web', 'restart']));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLUsabilityTestCase.Test168_MergeKeyEdgeCases;
var
  Doc: TYAMLDocument;
  Map: TYAMLMapping;
  Text: string;
  I: Integer;
begin
  Doc := ParseYAML(
    'a: &a {x: 1}' + LF +
    'b: &b {<<: *a, y: 2}' + LF +
    'nested: {<<: *b}' + LF +
    'quoted: {"<<": *a}' + LF +
    'tagged: {!!merge <<: *a}' + LF +
    'scalar: {<<: 5}' + LF +
    'mixed: {<<: [*a, 7, [z]]}' + LF);
  try
    AssertEquals('merges of merges', 1, Doc.GetInteger(['nested', 'x']));
    AssertEquals(2, Doc.GetInteger(['nested', 'y']));
    AssertNull('a quoted << is a plain key', Doc.FindPath(['quoted', 'x']));
    AssertEquals('!!merge', 1, Doc.GetInteger(['tagged', 'x']));
    AssertNull('a scalar to merge is ignored', Doc.FindPath(['scalar', 'x']));
    AssertEquals('non-mappings in the list are skipped', 1, Doc.GetInteger(['mixed', 'x']));
  finally
    Doc.Free;
  end;

  { A mapping that merges itself: lookups end }
  Doc := ParseYAML('&s {<<: *s, k: v}');
  try
    AssertEquals('v', Doc.GetString(['k']));
    AssertNull(Doc.FindPath(['missing']));
  finally
    Doc.Free;
  end;

  { 30 levels, each merging the level below twice: a missing key is still
    found missing quickly because each mapping is searched once }
  Text := 'l0: &l0 {k: v}' + LF;
  for I := 1 to 30 do
    Text := Text + Format('l%d: &l%d {<<: [*l%d, *l%d]}', [I, I, I - 1, I - 1]) + LF;
  Doc := ParseYAML(Text);
  try
    AssertEquals('v', Doc.GetString(['l30', 'k']));
    AssertNull(Doc.FindPath(['l30', 'missing']));
  finally
    Doc.Free;
  end;

  { Built mappings follow << too }
  Map := YAMLMapping(['base', YAMLMapping(['k', 'v'])]);
  try
    Map.Add('child', YAMLMapping(['<<', TYAMLAlias.Create('base', Map.Find('base'))]));
    AssertTrue(TYAMLMapping(Map.Find('child')).MergeKeys);
    AssertEquals('v', Map.GetString(['child', 'k']));
  finally
    Map.Free;
  end;
end;

function ParseError(const AYAML: string): EYAMLParserException;
begin
  Result := nil;
  try
    ParseYAML(AYAML).Free;
  except
    on E: EYAMLParserException do
      Result := EYAMLParserException.Create(E.Reason, E.Mark, E.Snippet);
  end;
end;

procedure TYAMLUsabilityTestCase.Test169_ErrorSnippets;
var
  E: EYAMLParserException;
begin
  { Scanner error }
  E := ParseError('name: app' + LF + 'port: 80: 81' + LF);
  try
    AssertNotNull(E);
    AssertEquals(2, E.Line);
    AssertEquals(' 2 | port: 80: 81' + LineEnding + '   | ' + StringOfChar(' ', E.Column - 1) + '^',
      E.Snippet);
  finally
    E.Free;
  end;

  { Parser error }
  E := ParseError('a:' + LF + '  - b' + LF + '  c: d' + LF);
  try
    AssertNotNull(E);
    AssertTrue(E.Snippet, Pos(' 3 |   c: d', E.Snippet) = 1);
  finally
    E.Free;
  end;

  { Composer errors }
  E := ParseError('a: 1' + LF + 'b: *nope' + LF);
  try
    AssertNotNull(E);
    AssertEquals(' 2 | b: *nope' + LineEnding + '   |    ^', E.Snippet);
  finally
    E.Free;
  end;
  E := ParseError('key: 1' + LF + 'key: 2' + LF);
  try
    AssertNotNull(E);
    AssertEquals(' 2 | key: 2' + LineEnding + '   | ^', E.Snippet);
  finally
    E.Free;
  end;

  { Malformed bytes have no line to show }
  E := ParseError('a: '#$FF);
  try
    AssertNotNull(E);
    AssertEquals('', E.Snippet);
  finally
    E.Free;
  end;
end;

procedure TYAMLUsabilityTestCase.Test170_SnippetLayout;
var
  Line, Snippet: string;
begin
  { Tabs are repeated so the caret lines up; columns count characters }
  AssertEquals(' 1 | x'#9'yz' + LineEnding + '   |  '#9'^', YAMLSnippet('x'#9'yz', YAMLMark(1, 3, 2)));
  AssertEquals(' 1 | '#$C3#$A9': [' + LineEnding + '   |    ^', YAMLSnippet(#$C3#$A9': [', YAMLMark(1, 4, 4)));
  AssertEquals('the gutter widens', ' 12 | b' + LineEnding + '    | ^',
    YAMLSnippet('a' + LF + 'b' + LF, YAMLMark(12, 1, 2)));
  AssertEquals('at the end of a line', ' 1 | ab' + LineEnding + '   |   ^',
    YAMLSnippet('ab' + LF + 'c', YAMLMark(1, 3, 2)));
  AssertEquals('outside the text', '', YAMLSnippet('ab', YAMLMark(1, 9, 8)));

  { Long lines show a window around the caret }
  Line := StringOfChar('a', 199) + 'X' + StringOfChar('b', 200);
  Snippet := YAMLSnippet(Line, YAMLMark(1, 200, 199));
  AssertEquals(' 1 | ...' + StringOfChar('a', 40) + 'X' + StringOfChar('b', 59) + '...' + LineEnding +
    '   | ' + StringOfChar(' ', 43) + '^', Snippet);
end;

function UTC(AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilli: Word): TDateTime;
begin
  Result := EncodeDate(AYear, AMonth, ADay) + EncodeTime(AHour, AMinute, ASecond, AMilli);
end;

procedure TYAMLUsabilityTestCase.Test171_Timestamps;
const
  Milli = 1 / MSecsPerDay;
  Valid: array[0..6] of string = ('2001-12-15T02:59:43.1Z', '2001-12-14t21:59:43.10-05:00',
    '2001-12-14 21:59:43.10 -5', '2001-12-15 2:59:43.10', '2001-12-15T02:59:43.1 Z',
    '2001-12-15T08:29:43.1+05:30', '2001-12-15T02:59:43.100000000');
  Invalid: array[0..9] of string = ('2001-1-15', '2001-13-01', '2001-02-30', 'hello', '2001-12-14T25:00:00',
    '2001-12-14T21:59', '2001-12-14T21:59:43+05:99', '2001-12-14x', '01-12-14', '2001-12-14T21:59:43 PST');
var
  Text: string;
  Value: TDateTime;
begin
  AssertTrue(YAMLTextToDateTime('2001-12-14', Value));
  AssertEquals(EncodeDate(2001, 12, 14), Value, Milli);
  for Text in Valid do
  begin
    AssertTrue(Text, YAMLTextToDateTime(Text, Value));
    AssertEquals(Text, UTC(2001, 12, 15, 2, 59, 43, 100), Value, Milli);
  end;
  AssertTrue(YAMLTextToDateTime('2002-1-1 1:02:03', Value));
  AssertEquals(UTC(2002, 1, 1, 1, 2, 3, 0), Value, Milli);
  for Text in Invalid do
    AssertFalse(Text, YAMLTextToDateTime(Text, Value));

  AssertEquals('2001-12-14', YAMLDateTimeToText(EncodeDate(2001, 12, 14)));
  AssertEquals('2001-12-14T21:59:43Z', YAMLDateTimeToText(UTC(2001, 12, 14, 21, 59, 43, 0)));
  AssertEquals('2001-12-14T21:59:43.1Z', YAMLDateTimeToText(UTC(2001, 12, 14, 21, 59, 43, 100)));
  AssertEquals('2001-12-14T00:00:00.005Z', YAMLDateTimeToText(UTC(2001, 12, 14, 0, 0, 0, 5)));
end;

procedure TYAMLUsabilityTestCase.Test172_TimestampLookups;
var
  Doc: TYAMLDocument;
  Value: TDateTime;
begin
  Doc := ParseYAML('created: 2001-12-14T21:59:43Z' + LF + 'day: 2002-12-14' + LF + 'name: app' + LF +
    'none: ~' + LF);
  try
    AssertEquals(UTC(2001, 12, 14, 21, 59, 43, 0), Doc.GetDateTime(['created']), 1e-9);
    AssertEquals(EncodeDate(2002, 12, 14), Doc.FindPath(['day']).AsDateTime, 1e-9);
    AssertEquals('default when missing', 7, Doc.GetDateTime(['nope'], 7), 0);
    AssertEquals('default when null', 7, Doc.GetDateTime(['none'], 7), 0);
    AssertTrue(Doc.TryGetDateTime(['day'], Value));
    AssertFalse(Doc.TryGetDateTime(['name'], Value));
    AssertEquals(0, Value, 0);
    try
      Doc.GetDateTime(['name']);
      Fail('expected EYAMLException');
    except
      on E: EYAMLException do
        AssertEquals('name: expected a timestamp, found "app" at line 3, column 7', E.Message);
    end;
  finally
    Doc.Free;
  end;

  { Built timestamps are written plain and read back }
  Doc := TYAMLDocument.Create(YAMLMapping(['when', YAMLDateTime(UTC(2026, 12, 10, 8, 30, 0, 0))]));
  try
    AssertEquals('when: 2026-12-10T08:30:00Z' + LF, SerializeYAML(Doc));
  finally
    Doc.Free;
  end;
end;

initialization
  RegisterTest(TYAMLUsabilityTestCase);

end.
