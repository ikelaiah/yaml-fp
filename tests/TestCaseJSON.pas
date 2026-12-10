unit TestCaseJSON;

(* JSON bridge (YAML.JSON) and input size limits *)

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, Classes, fpcunit, testregistry, fpjson, YAML, YAML.JSON;

type
  TYAMLJSONTestCase = class(TTestCase)
  private
    procedure AssertJSONError(const AYAML, AMessagePart: string);
  published
    procedure Test173_InputSizeLimit;
    procedure Test174_YAMLToJSON;
    procedure Test175_KeysAndMergeKeys;
    procedure Test176_NoJSONForm;
    procedure Test177_AliasExpansionLimit;
    procedure Test178_JSONToYAML;
    procedure Test179_Unicode;
    procedure Test180_JSONDataRoundTrip;
    procedure Test182_JSONTextReader;
  end;

implementation

const
  LF = #10;

function YAMLToJSONCompact(const AYAML: string; const APath: array of const): string; overload;
var
  Doc: TYAMLDocument;
  Options: TYAMLJSONOptions;
begin
  Options := DefaultYAMLJSONOptions;
  Options.Indent := 0;
  Doc := ParseYAML(AYAML);
  try
    Result := YAMLToJSON(Doc.FindPath(APath), Options);
  finally
    Doc.Free;
  end;
end;

function YAMLToJSONCompact(const AYAML: string): string; overload;
begin
  Result := YAMLToJSONCompact(AYAML, []);
end;

procedure TYAMLJSONTestCase.Test173_InputSizeLimit;
var
  Options: TYAMLParseOptions;
  Stream: TStringStream;
begin
  Options := DefaultYAMLParseOptions;
  AssertEquals('no limit by default', 0, Options.MaxInputBytes);
  Options.MaxInputBytes := 10;
  ParseYAML('key: 12345', Options).Free;  // exactly 10 bytes
  try
    ParseYAML('key: 123456', Options).Free;
    Fail('expected EYAMLParserException');
  except
    on E: EYAMLParserException do
      AssertEquals('input is 11 bytes, more than the limit of 10 at line 1, column 1', E.Message);
  end;
  try
    ParseYAMLAll('a: 1' + LF + '---' + LF + 'b: 2', Options).Free;
    Fail('expected EYAMLParserException');
  except
    on E: EYAMLParserException do
      AssertEquals(1, E.Line);
  end;

  { Streams are checked before anything is read }
  Stream := TStringStream.Create('key: ' + StringOfChar('x', 100));
  try
    try
      ParseYAMLFromStream(Stream, Options).Free;
      Fail('expected EYAMLParserException');
    except
      on E: EYAMLParserException do
        AssertEquals('nothing read', 0, Stream.Position);
    end;
  finally
    Stream.Free;
  end;
end;

procedure TYAMLJSONTestCase.Test174_YAMLToJSON;
const
  Source =
    'name: app' + LF +
    'port: 8080' + LF +
    'ratio: 0.5' + LF +
    'on: true' + LF +
    'tags: [web, api]' + LF +
    'none: ~' + LF +
    'empty: []' + LF +
    'obj: {}' + LF +
    'hex: 0x1F' + LF +
    'text: "line' + '\n' + 'two \"q\" \\"' + LF +
    'when: 2001-12-14' + LF;
var
  Doc: TYAMLDocument;
  Options: TYAMLJSONOptions;
begin
  Doc := ParseYAML(Source);
  try
    AssertEquals(
      '{' + LF +
      '  "name": "app",' + LF +
      '  "port": 8080,' + LF +
      '  "ratio": 0.5,' + LF +
      '  "on": true,' + LF +
      '  "tags": [' + LF +
      '    "web",' + LF +
      '    "api"' + LF +
      '  ],' + LF +
      '  "none": null,' + LF +
      '  "empty": [],' + LF +
      '  "obj": {},' + LF +
      '  "hex": 31,' + LF +
      '  "text": "line\ntwo \"q\" \\",' + LF +
      '  "when": "2001-12-14"' + LF +
      '}', YAMLToJSON(Doc.Root));
    Options := DefaultYAMLJSONOptions;
    Options.Indent := 0;
    AssertEquals('{"name":"app","port":8080,"ratio":0.5,"on":true,"tags":["web","api"],' +
      '"none":null,"empty":[],"obj":{},"hex":31,"text":"line\ntwo \"q\" \\","when":"2001-12-14"}',
      YAMLToJSON(Doc.Root, Options));
  finally
    Doc.Free;
  end;
  AssertEquals('scalars at the root', '"plain"', YAMLTextToJSON('plain'));
  AssertEquals('control characters', '"a\u0001b\tc"', YAMLTextToJSON('"a\x01b\tc"'));
  AssertEquals('big integers', '18446744073709551615', YAMLTextToJSON('18446744073709551615'));
  AssertEquals('floats', '[1e-07,100.0,-0.0]', YAMLToJSONCompact('[1e-7, 100.0, -0.0]'));
end;

procedure TYAMLJSONTestCase.Test175_KeysAndMergeKeys;
begin
  AssertEquals('keys in canonical form', '{"1":"a","31":"b","null":"c","true":"d","1.5":"e","x":"f"}',
    YAMLToJSONCompact('1: a' + LF + '0x1F: b' + LF + '~: c' + LF + 'True: d' + LF + '1.50: e' + LF + 'x: f'));
  AssertEquals('a repeated key keeps its place with the later value', '{"1":"b","2":"c"}',
    YAMLToJSONCompact('1: a' + LF + '2: c' + LF + '"1": b'));
  AssertEquals('merged keys where << stands; own keys win', '{"c":3,"b":2,"a":9}',
    YAMLToJSONCompact('base: &b {a: 1, b: 2}' + LF + 'x:' + LF + '  c: 3' + LF + '  <<: *b' + LF + '  a: 9',
      ['x']));
  AssertEquals('earlier merges win', '{"k":1,"j":2}',
    YAMLToJSONCompact('a: &a {k: 1}' + LF + 'b: &b {k: 0, j: 2}' + LF + 'x: {<<: [*a, *b]}', ['x']));
  AssertEquals('merges of merges', '{"k":1,"j":2}',
    YAMLToJSONCompact('a: &a {k: 1}' + LF + 'b: &b {<<: *a, j: 2}' + LF + 'x: {<<: *b}', ['x']));
  AssertEquals('aliases expand', '{"a":[1,2],"b":[1,2]}', YAMLToJSONCompact('a: &x [1, 2]' + LF + 'b: *x'));
end;

procedure TYAMLJSONTestCase.AssertJSONError(const AYAML, AMessagePart: string);
begin
  try
    YAMLTextToJSON(AYAML);
    Fail('expected EYAMLException containing "' + AMessagePart + '"');
  except
    on E: EYAMLException do
      AssertTrue(E.Message, Pos(AMessagePart, E.Message) > 0);
  end;
end;

procedure TYAMLJSONTestCase.Test176_NoJSONForm;
begin
  { heaptrc checks that partial results are freed }
  AssertJSONError('a: [1, .inf]', 'JSON has no value for .inf at line 1, column 8');
  AssertJSONError('b: .NaN', 'JSON has no value for .NaN at line 1, column 4');
  AssertJSONError('? [a]' + LF + ': b', 'a JSON key must be a scalar; found a sequence at line 1, column 3');
  AssertJSONError('&s [1, *s]', 'a recursive alias has no JSON form at line 1, column 1');
end;

procedure TYAMLJSONTestCase.Test177_AliasExpansionLimit;
const
  Laughs =
    'a: &a [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]' + LF +
    'b: &b [*a, *a, *a, *a, *a, *a, *a, *a, *a, *a]' + LF +
    'c: [*b, *b, *b, *b, *b, *b, *b, *b, *b, *b]' + LF;
var
  Doc: TYAMLDocument;
  Options: TYAMLJSONOptions;
  Data: TJSONData;
begin
  Doc := ParseYAML(Laughs);
  try
    { 1,220 values come from aliases }
    Options := DefaultYAMLJSONOptions;
    Options.MaxAliasExpansion := 1220;
    Data := YAMLToJSONData(Doc.Root, Options);
    try
      AssertEquals(10, Data.FindPath('c[9][9]').Count);
    finally
      Data.Free;
    end;
    Options.MaxAliasExpansion := 1219;
    try
      YAMLToJSON(Doc.Root, Options);
      Fail('expected EYAMLException');
    except
      on E: EYAMLException do
        AssertEquals('aliases expand to more than 1219 values; ' +
          'raise TYAMLJSONOptions.MaxAliasExpansion if this input is trusted', E.Message);
    end;
  finally
    Doc.Free;
  end;
end;

procedure TYAMLJSONTestCase.Test178_JSONToYAML;
begin
  AssertEquals(
    'name: app' + LF +
    'ports:' + LF +
    '  - 80' + LF +
    '  - 443' + LF +
    'ratio: 1.5' + LF +
    'ok: true' + LF +
    'none: null' + LF +
    'text: ''true''' + LF +
    'nested:' + LF +
    '  a: []' + LF +
    '  b: {}' + LF +
    'big: 18446744073709551615' + LF,
    JSONTextToYAML('{"name": "app", "ports": [80, 443], "ratio": 1.5, "ok": true, "none": null, ' +
      '"text": "true", "nested": {"a": [], "b": {}}, "big": 18446744073709551615}'));
  AssertEquals('- 1' + LF + '- two' + LF, JSONTextToYAML('[1, "two"]'));
  try
    JSONTextToYAML('{"a": }');
    Fail('expected EYAMLException');
  except
    on E: EYAMLException do
      AssertTrue(E.Message, Pos('invalid JSON: ', E.Message) = 1);
  end;
end;

procedure TYAMLJSONTestCase.Test179_Unicode;
const
  Cafe = 'caf'#$C3#$A9' '#$E6#$97#$A5#$E6#$9C#$AC;  // UTF-8 bytes of "caf\u00e9 \u65e5\u672c"
begin
  AssertEquals('k: ' + Cafe + LF, JSONTextToYAML('{"k": "caf\u00e9 \u65e5\u672c"}'));
  AssertEquals(Cafe + ': 1' + LF, JSONTextToYAML('{"' + Cafe + '": 1}'));
  AssertEquals('UTF-8 is kept', '{"' + Cafe + '":"' + Cafe + '"}', YAMLToJSONCompact(Cafe + ': ' + Cafe));
  AssertEquals('line and paragraph separators are escaped', '"a\u2028b\u2029c"',
    YAMLTextToJSON('"a\Lb\Pc"'));
end;

procedure TYAMLJSONTestCase.Test180_JSONDataRoundTrip;
const
  Source =
    'service:' + LF +
    '  image: app:1.0' + LF +
    '  ports:' + LF +
    '    - 80' + LF +
    '    - 443' + LF +
    '  env:' + LF +
    '    DEBUG: false' + LF +
    '    RATIO: 0.25' + LF +
    '    EMPTY: null' + LF;
var
  Doc: TYAMLDocument;
  Data: TJSONData;
  Node: TYAMLNode;
begin
  Doc := ParseYAML(Source);
  try
    Data := YAMLToJSONData(Doc.Root);
    try
      AssertEquals(443, Data.FindPath('service.ports[1]').AsInteger);
      Node := JSONToYAML(Data);
      try
        AssertEquals(Source, SerializeYAML(Node));
      finally
        Node.Free;
      end;
    finally
      Data.Free;
    end;
  finally
    Doc.Free;
  end;
end;

{ JSON text is read by yaml-fp itself (no code page conversions): strict
  RFC 8259, numbers kept as written, '<<' kept as an ordinary key }
procedure TYAMLJSONTestCase.Test182_JSONTextReader;

  procedure AssertInvalid(const AJSON, AReason: string);
  begin
    try
      JSONTextToYAML(AJSON);
      Fail('expected an error for ' + AJSON);
    except
      on E: EYAMLException do
        AssertTrue(AJSON + ': ' + E.Message, (Pos('invalid JSON: ', E.Message) = 1) and
          (Pos(AReason, E.Message) > 0));
    end;
  end;

var
  Text: string;
  I: Integer;
begin
  AssertEquals('numbers keep their text', '- 1e2' + LF + '- -0' + LF + '- 0.50' + LF +
    '- 123456789012345678901234567890' + LF,
    JSONTextToYAML('[1e2, -0, 0.50, 123456789012345678901234567890]'));
  AssertEquals('surrogate pairs', '"'#$F0#$9F#$98#$80' / \b"' + LF,
    JSONTextToYAML('"\ud83d\ude00 \/ \b"'));
  AssertEquals('<< is an ordinary key', '''<<'':' + LF + '  a: 1' + LF,
    JSONTextToYAML('{"<<": {"a": 1}}'));
  AssertEquals('and stays one on the way back', '{"<<":{"a":1}}',
    YAMLToJSONCompact(JSONTextToYAML('{"<<": {"a": 1}}')));
  AssertEquals('byte order mark', 'bom: true' + LF, JSONTextToYAML(#$EF#$BB#$BF'{"bom": true}'));
  AssertEquals('{}' + LF, JSONTextToYAML(' {} '));
  AssertEquals('null' + LF, JSONTextToYAML('null'));

  AssertInvalid('[1, 2,]', 'expected a value, found "]" at line 1, column 7');
  AssertInvalid('{"a": 1,}', 'expected a key in double quotes');
  AssertInvalid('{a: 1}', 'expected a key in double quotes');
  AssertInvalid('[01]', 'leading zeros');
  AssertInvalid('[1.]', 'expected a digit');
  AssertInvalid('"abc', 'unterminated string');
  AssertInvalid('"\ud83d x"', 'high surrogate');
  AssertInvalid('"\ude00"', 'low surrogate');
  AssertInvalid('"\x"', 'invalid escape');
  AssertInvalid('"a'#1'b"', 'control character');
  AssertInvalid('"a'#$FF'b"', 'invalid UTF-8');
  AssertInvalid('[1] x', 'unexpected text after the value');
  AssertInvalid('[tru]', 'expected true');
  AssertInvalid('', 'found the end of the text');
  AssertInvalid('{"a": 1,' + LF + ' "a": 2}', 'duplicate key "a" at line 2');

  { Past 32 keys, duplicates are found through a sorted index }
  Text := '{';
  for I := 1 to 40 do
    Text := Text + Format('"k%d": %d, ', [I, I]);
  AssertInvalid(Text + '"k7": 0}', 'duplicate key "k7"');
  AssertTrue('41 keys', Pos('k41: 41', JSONTextToYAML(Text + '"k41": 41}')) > 0);

  Text := '';
  for I := 1 to 600 do
    Text := Text + '[';
  AssertInvalid(Text, 'nesting deeper than 512 levels');
end;

initialization
  RegisterTest(TYAMLJSONTestCase);

end.
