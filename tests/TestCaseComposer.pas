unit TestCaseComposer;

(* Node tree tests: composer, resolver, path lookups and the node API *)

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, Classes, Math, fpcunit, testregistry, YAML, YAML.Types;

type
  TYAMLComposerTestCase = class(TTestCase)
  private
    procedure AssertKind(const AYAML: string; AKind: TYAMLScalarKind; ASchema: TYAMLSchema = ysCore);
    procedure AssertParseError(const AYAML: string; ALine: Integer; const AOptions: TYAMLParseOptions);
  published
    procedure Test110_ParseAndLookUp;
    procedure Test111_PathsWithIndexes;
    procedure Test112_DefaultsForMissingAndNull;
    procedure Test113_TypeErrorsNamePathAndPosition;
    procedure Test114_CoreSchema;
    procedure Test115_JSONSchema;
    procedure Test116_FailsafeSchema;
    procedure Test117_Integers;
    procedure Test118_Floats;
    procedure Test119_ExplicitTags;
    procedure Test120_AnchorsAndAliases;
    procedure Test121_AliasesAreNotCopied;
    procedure Test122_MultipleDocuments;
    procedure Test123_DuplicateKeys;
    procedure Test124_MaxDepth;
    procedure Test125_MappingAPI;
    procedure Test126_SequenceAPI;
    procedure Test127_NodeMetadata;
    procedure Test128_DocumentAndStreamOwnership;
    procedure Test129_FilesAndStreams;
    procedure Test130_InvalidInputRaises;
  end;

implementation

const
  LF = #10;

procedure TYAMLComposerTestCase.AssertKind(const AYAML: string; AKind: TYAMLScalarKind; ASchema: TYAMLSchema);
var
  Options: TYAMLParseOptions;
  Doc: TYAMLDocument;
begin
  Options := DefaultYAMLParseOptions;
  Options.Schema := ASchema;
  Doc := ParseYAML(AYAML, Options);
  try
    AssertEquals('Kind of ' + AYAML, Ord(AKind), Ord(Doc.Root.AsScalar.ScalarKind));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.AssertParseError(const AYAML: string; ALine: Integer;
  const AOptions: TYAMLParseOptions);
var
  Doc: TYAMLDocument;
begin
  try
    Doc := ParseYAML(AYAML, AOptions);
  except
    on E: EYAMLParserException do
    begin
      if ALine > 0 then
        AssertEquals('Error line (' + E.Message + ')', ALine, E.Line);
      Exit;
    end;
  end;
  Doc.Free;
  Fail('Expected a parse error for: ' + AYAML);
end;

procedure TYAMLComposerTestCase.Test110_ParseAndLookUp;
var
  Doc: TYAMLDocument;
begin
  Doc := ParseYAML('server:' + LF + '  host: localhost' + LF + '  port: 8080' + LF
    + '  ratio: 0.75' + LF + '  tls: true' + LF);
  try
    AssertEquals('localhost', Doc.GetString(['server', 'host']));
    AssertEquals('Integer', 8080, Doc.GetInteger(['server', 'port']));
    AssertEquals('Float', 0.75, Doc.GetFloat(['server', 'ratio']), 0);
    AssertTrue('Boolean', Doc.GetBoolean(['server', 'tls']));
    AssertEquals('Integer text', '8080', Doc.GetString(['server', 'port']));
    AssertNotNull('Mapping', Doc.GetMapping(['server']));
    AssertNull('Not a sequence', Doc.GetSequence(['server']));
    AssertEquals('Pairs', 4, Doc.GetMapping(['server']).Count);
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test111_PathsWithIndexes;
var
  Doc: TYAMLDocument;
begin
  Doc := ParseYAML('ports: [8080, 8081]' + LF + 'servers:' + LF + '  - name: a' + LF
    + '  - name: b' + LF + 'codes:' + LF + '  404: missing' + LF);
  try
    AssertEquals('Index', 8081, Doc.GetInteger(['ports', 1]));
    AssertEquals('Index then key', 'b', Doc.GetString(['servers', 1, 'name']));
    AssertEquals('Integer step on a mapping', 'missing', Doc.GetString(['codes', 404]));
    AssertNull('Index past the end', Doc.FindPath(['ports', 2]));
    AssertNull('Negative index', Doc.FindPath(['ports', -1]));
    AssertNull('Key into a sequence', Doc.FindPath(['ports', 'x']));
    AssertNull('Step into a scalar', Doc.FindPath(['ports', 0, 'x']));
    AssertTrue('Empty path is the root', Doc.FindPath([]) = Doc.Root);
    AssertEquals('Path text', 'servers[1].name', YAMLPathToText(['servers', 1, 'name']));
    AssertEquals('Root path text', '(root)', YAMLPathToText([]));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test112_DefaultsForMissingAndNull;
var
  Doc: TYAMLDocument;
begin
  Doc := ParseYAML('a: ~' + LF + 'b:' + LF + 'c: null' + LF);
  try
    AssertEquals('Missing', 'def', Doc.GetString(['x'], 'def'));
    AssertEquals('Null ~', 'def', Doc.GetString(['a'], 'def'));
    AssertEquals('Empty value', 7, Doc.GetInteger(['b'], 7));
    AssertEquals('Null word', 1.5, Doc.GetFloat(['c'], 1.5), 0);
    AssertTrue('Boolean default', Doc.GetBoolean(['x', 'y'], True));
    AssertTrue('IsNull', Doc.FindPath(['a']).IsNull);
    AssertEquals('Null AsString', '', Doc.FindPath(['a']).AsString);
    AssertEquals('Null keeps its text', '~', Doc.FindPath(['a']).AsScalar.Value);
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test113_TypeErrorsNamePathAndPosition;
var
  Doc: TYAMLDocument;
begin
  Doc := ParseYAML('server:' + LF + '  port: "8080"' + LF + '  hosts: [a]' + LF);
  try
    try
      Doc.GetInteger(['server', 'port'], 0);
      Fail('Quoted number is a string');
    except
      on E: EYAMLException do
        AssertEquals('server.port: expected an integer, found a string at line 2, column 9', E.Message);
    end;
    try
      Doc.GetString(['server', 'hosts']);
      Fail('Sequence is not a scalar');
    except
      on E: EYAMLException do
        AssertEquals('server.hosts: expected a scalar, found a sequence at line 3, column 10', E.Message);
    end;
    try
      Doc.Root.AsSequence;
      Fail('Mapping is not a sequence');
    except
      on E: EYAMLException do
        AssertTrue(E.Message, Pos('expected a sequence, found a mapping', E.Message) = 1);
    end;
    try
      Doc.FindPath([1.5]);
      Fail('Float path step');
    except
      on E: EYAMLException do
        AssertEquals('path steps must be strings or integers', E.Message);
    end;
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test114_CoreSchema;
begin
  AssertKind('~', yskNull);
  AssertKind('null', yskNull);
  AssertKind('NULL', yskNull);
  AssertKind('', yskNull);
  AssertKind('true', yskBoolean);
  AssertKind('False', yskBoolean);
  AssertKind('TRUE', yskBoolean);
  AssertKind('yes', yskString);   // YAML 1.1 only
  AssertKind('no', yskString);
  AssertKind('on', yskString);
  AssertKind('12', yskInteger);
  AssertKind('-12', yskInteger);
  AssertKind('+12', yskInteger);
  AssertKind('0o17', yskInteger);
  AssertKind('0x1F', yskInteger);
  AssertKind('012', yskInteger);
  AssertKind('0b101', yskString);
  AssertKind('1_000', yskString);
  AssertKind('1.5', yskFloat);
  AssertKind('-.5', yskFloat);
  AssertKind('5.', yskFloat);
  AssertKind('1e3', yskFloat);
  AssertKind('1.5E-3', yskFloat);
  AssertKind('.inf', yskFloat);
  AssertKind('-.Inf', yskFloat);
  AssertKind('.NaN', yskFloat);
  AssertKind('.', yskString);
  AssertKind('1e', yskString);
  AssertKind('nan', yskString);
  AssertKind('"12"', yskString);
  AssertKind('''true''', yskString);
  AssertKind('|' + LF + '  12' + LF, yskString);
  AssertKind('2001-12-14', yskString);
end;

procedure TYAMLComposerTestCase.Test115_JSONSchema;
var
  Options: TYAMLParseOptions;
begin
  AssertKind('null', yskNull, ysJSON);
  AssertKind('true', yskBoolean, ysJSON);
  AssertKind('-12', yskInteger, ysJSON);
  AssertKind('1.5e3', yskFloat, ysJSON);
  AssertKind('"x"', yskString, ysJSON);
  Options := DefaultYAMLParseOptions;
  Options.Schema := ysJSON;
  AssertParseError('a: hello', 1, Options);
  AssertParseError('a: ~', 1, Options);
  AssertParseError('a: 012', 1, Options);
  AssertParseError('a: True', 1, Options);
end;

procedure TYAMLComposerTestCase.Test116_FailsafeSchema;
begin
  AssertKind('12', yskString, ysFailsafe);
  AssertKind('true', yskString, ysFailsafe);
  AssertKind('~', yskString, ysFailsafe);
  AssertKind('!!int 12', yskInteger, ysFailsafe);
end;

procedure TYAMLComposerTestCase.Test117_Integers;
var
  Doc: TYAMLDocument;
begin
  Doc := ParseYAML('[0o17, 0x1F, 0xff, -42, +7, 9223372036854775807, -9223372036854775808, '
    + '9223372036854775808, 0o8]');
  try
    AssertEquals('Octal', 15, Doc.GetInteger([0]));
    AssertEquals('Hex', 31, Doc.GetInteger([1]));
    AssertEquals('Lower-case hex', 255, Doc.GetInteger([2]));
    AssertEquals('Negative', -42, Doc.GetInteger([3]));
    AssertEquals('Plus sign', 7, Doc.GetInteger([4]));
    AssertEquals('Int64 max', High(Int64), Doc.GetInteger([5]));
    AssertEquals('Int64 min', Low(Int64), Doc.GetInteger([6]));
    AssertEquals('Too large keeps its text', '9223372036854775808', Doc.GetString([7]));
    AssertEquals('Too large as float', 9223372036854775808.0, Doc.GetFloat([7]), 1e4);
    try
      Doc.GetInteger([7]);
      Fail('Out of range');
    except
      on E: EYAMLException do
        AssertTrue(E.Message, Pos('out of range', E.Message) > 0);
    end;
    AssertEquals('0o8 is not octal', Ord(yskString), Ord(Doc.FindPath([8]).AsScalar.ScalarKind));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test118_Floats;
var
  Doc: TYAMLDocument;
begin
  Doc := ParseYAML('[1.5, -.5, 1e3, .inf, -.Inf, .nan, 3, 2.5E-1]');
  try
    AssertEquals('Plain', 1.5, Doc.GetFloat([0]), 0);
    AssertEquals('Leading dot', -0.5, Doc.GetFloat([1]), 0);
    AssertEquals('Exponent', 1000, Doc.GetFloat([2]), 0);
    AssertTrue('Infinity', IsInfinite(Doc.GetFloat([3])) and (Doc.GetFloat([3]) > 0));
    AssertTrue('Negative infinity', IsInfinite(Doc.GetFloat([4])) and (Doc.GetFloat([4]) < 0));
    AssertTrue('NaN', IsNan(Doc.GetFloat([5])));
    AssertEquals('Integer widens', 3, Doc.GetFloat([6]), 0);
    AssertEquals('Upper-case exponent', 0.25, Doc.GetFloat([7]), 0);
    try
      Doc.GetInteger([0]);
      Fail('A float is not an integer');
    except
      on E: EYAMLException do
        AssertTrue(E.Message, Pos('expected an integer, found a float', E.Message) > 0);
    end;
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test119_ExplicitTags;
var
  Doc: TYAMLDocument;
begin
  Doc := ParseYAML('a: !!str 12' + LF + 'b: !!int "12"' + LF + 'c: !local x' + LF
    + 'd: ! 12' + LF + 'e: 12' + LF + 'f: !!float 1' + LF + 'g: !!map {}' + LF);
  try
    AssertEquals('!!str', Ord(yskString), Ord(Doc.FindPath(['a']).AsScalar.ScalarKind));
    AssertEquals('!!str tag', YAMLTagStr, Doc.FindPath(['a']).Tag);
    AssertEquals('!!int on a quoted scalar', 12, Doc.GetInteger(['b']));
    AssertEquals('Local tag kept', '!local', Doc.FindPath(['c']).Tag);
    AssertEquals('Local tag resolves to itself', '!local', Doc.FindPath(['c']).ResolvedTag);
    AssertEquals('Local tag gives a string', Ord(yskString), Ord(Doc.FindPath(['c']).AsScalar.ScalarKind));
    AssertEquals('Non-specific tag', '!', Doc.FindPath(['d']).Tag);
    AssertEquals('Non-specific tag gives a string', YAMLTagStr, Doc.FindPath(['d']).ResolvedTag);
    AssertEquals('Untagged', '', Doc.FindPath(['e']).Tag);
    AssertEquals('Resolved untagged', YAMLTagInt, Doc.FindPath(['e']).ResolvedTag);
    AssertEquals('!!float on an integer', 1, Doc.GetFloat(['f']), 0);
    AssertEquals('Mapping tag', YAMLTagMap, Doc.FindPath(['g']).ResolvedTag);
    AssertEquals('Root mapping tag', YAMLTagMap, Doc.Root.ResolvedTag);
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test120_AnchorsAndAliases;
var
  Doc: TYAMLDocument;
  Seq: TYAMLSequence;
  Alias: TYAMLAlias;
begin
  Doc := ParseYAML('base: &b {x: 1}' + LF + 'copy: *b' + LF + 'name: &n Ann' + LF + 'who: *n' + LF
    + 'again: &n Bob' + LF + 'latest: *n' + LF);
  try
    AssertEquals('Through an alias', 1, Doc.GetInteger(['copy', 'x']));
    AssertEquals('Scalar alias', 'Ann', Doc.GetString(['who']));
    AssertEquals('Redefined anchor', 'Bob', Doc.GetString(['latest']));
    AssertEquals('Anchor name', 'b', Doc.FindPath(['base']).Anchor);
    Alias := Doc.Root.AsMapping.Find('copy') as TYAMLAlias;
    AssertEquals('Alias kind', Ord(ynkAlias), Ord(Alias.Kind));
    AssertEquals('Alias name', 'b', Alias.Name);
    AssertTrue('Alias target', Alias.Target = Doc.FindPath(['base']));
    AssertTrue('FindPath resolves aliases', Doc.FindPath(['copy']) = Doc.FindPath(['base']));
    AssertEquals('AsMapping on an alias', 1, Alias.AsMapping.Count);
  finally
    Doc.Free;
  end;
  { A recursive structure: the alias points at its own parent }
  Doc := ParseYAML('&a [x, *a]');
  try
    Seq := Doc.Root.AsSequence;
    AssertTrue('Recursive alias', Seq[1].Resolved = Seq);
    AssertEquals('Walk the cycle', 'x', Doc.GetString([1, 1, 1, 0]));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test121_AliasesAreNotCopied;
var
  Text: string;
  I: Integer;
  Doc: TYAMLDocument;
begin
  { "Billion laughs": 9 levels of 9 aliases would expand to 9^9 items if copied }
  Text := 'a0: &a0 [x]' + LF;
  for I := 1 to 9 do
    Text := Text + Format('a%d: &a%d [*a%d, *a%d, *a%d, *a%d, *a%d, *a%d, *a%d, *a%d, *a%d]',
      [I, I, I - 1, I - 1, I - 1, I - 1, I - 1, I - 1, I - 1, I - 1, I - 1]) + LF;
  Doc := ParseYAML(Text);
  try
    AssertEquals('Ten keys', 10, Doc.Root.AsMapping.Count);
    AssertEquals('Deep lookup through aliases', 'x', Doc.GetString(['a9', 8, 8, 8, 8, 8, 8, 8, 8, 8, 0]));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test122_MultipleDocuments;
var
  Stream: TYAMLStream;
  Doc: TYAMLDocument;
  Count: Integer;
begin
  Stream := ParseYAMLAll('%YAML 1.2' + LF + '%TAG !e! tag:e.com,2000:' + LF + '--- a' + LF + '...' + LF
    + '--- [b]' + LF + '---' + LF + 'c: d' + LF);
  try
    AssertEquals('Three documents', 3, Stream.Count);
    AssertEquals('First', 'a', Stream[0].Root.AsString);
    AssertEquals('Version', 2, Stream[0].VersionMinor);
    AssertEquals('Tag directive', '!e!', Stream[0].TagDirectives[0].Handle);
    AssertTrue('Explicit start', Stream[0].ExplicitStart);
    AssertTrue('Explicit end', Stream[0].ExplicitEnd);
    AssertEquals('No version on the second', 0, Stream[1].VersionMajor);
    AssertFalse('Implicit end', Stream[1].ExplicitEnd);
    AssertEquals('Third', 'd', Stream[2].GetString(['c']));
    Count := 0;
    for Doc in Stream do
      Inc(Count);
    AssertEquals('Enumerator', 3, Count);
  finally
    Stream.Free;
  end;
  Stream := ParseYAMLAll('# nothing' + LF);
  try
    AssertEquals('Empty stream', 0, Stream.Count);
  finally
    Stream.Free;
  end;
  Doc := ParseYAML('');
  try
    AssertTrue('Empty input gives a null root', Doc.Root.IsNull);
    AssertFalse('Implicit start', Doc.ExplicitStart);
    AssertEquals('Defaults on an empty document', 'd', Doc.GetString(['a'], 'd'));
  finally
    Doc.Free;
  end;
  AssertParseError('a' + LF + '---' + LF + 'b', 2, DefaultYAMLParseOptions);
end;

procedure TYAMLComposerTestCase.Test123_DuplicateKeys;
var
  Options: TYAMLParseOptions;
  Doc: TYAMLDocument;
  Text: string;
  I: Integer;
begin
  Options := DefaultYAMLParseOptions;
  AssertParseError('a: 1' + LF + 'b: 2' + LF + 'a: 3', 3, Options);
  AssertParseError('{a: 1, "a": 2}', 1, Options);
  { Many keys: the composer switches to a hash set }
  Text := '';
  for I := 1 to 40 do
    Text := Text + Format('k%d: %d', [I, I]) + LF;
  AssertParseError(Text + 'k7: x', 41, Options);
  Doc := ParseYAML(Text);
  Doc.Free;
  { Same text, different tags: distinct keys }
  Doc := ParseYAML('1: int' + LF + '"1": str');
  try
    AssertEquals('Distinct keys', 2, Doc.Root.AsMapping.Count);
    AssertEquals('First match by text', 'int', Doc.GetString(['1']));
  finally
    Doc.Free;
  end;
  { Empty keys may repeat (yaml-test-suite 2JQS) }
  Doc := ParseYAML(': a' + LF + ': b');
  try
    AssertEquals('Empty keys', 2, Doc.Root.AsMapping.Count);
  finally
    Doc.Free;
  end;
  Options.AllowDuplicateKeys := True;
  Doc := ParseYAML('a: 1' + LF + 'a: 2', Options);
  try
    AssertEquals('Duplicates allowed', 2, Doc.Root.AsMapping.Count);
    AssertEquals('Lookup finds the first', 1, Doc.GetInteger(['a']));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test124_MaxDepth;
var
  Options: TYAMLParseOptions;
  Doc: TYAMLDocument;
begin
  Options := DefaultYAMLParseOptions;
  AssertEquals('Default limit', 512, Options.MaxDepth);
  Doc := ParseYAML(StringOfChar('[', 100) + StringOfChar(']', 100));
  Doc.Free;
  AssertParseError(StringOfChar('[', 600) + StringOfChar(']', 600), 1, Options);
  Options.MaxDepth := 3;
  AssertParseError('a:' + LF + '  b:' + LF + '    c:' + LF + '      d: 1', 4, Options);
  Doc := ParseYAML('a:' + LF + '  b:' + LF + '    c: 1', Options);
  Doc.Free;
  Options.MaxDepth := 0;
  Doc := ParseYAML(StringOfChar('[', 600) + StringOfChar(']', 600), Options);
  Doc.Free;
end;

procedure TYAMLComposerTestCase.Test125_MappingAPI;
var
  Map: TYAMLMapping;
  Pair: TYAMLPair;
  Keys: string;
  Doc: TYAMLDocument;
begin
  Map := TYAMLMapping.Create;
  try
    Map.Add('b', TYAMLScalar.Create('1', yskInteger));
    Map.Add('a', TYAMLScalar.Create('x'));
    Map.Add(TYAMLScalar.Create('c'), TYAMLScalar.Create('', yskNull));
    AssertEquals('Count', 3, Map.Count);
    AssertEquals('Insertion order', 'b', Map.KeyText[0]);
    AssertEquals('IndexOf', 1, Map.IndexOf('a'));
    AssertEquals('Missing', -1, Map.IndexOf('z'));
    AssertTrue('Contains', Map.Contains('c'));
    AssertEquals('Find', 'x', Map.Find('a').AsString);
    AssertNull('Find missing', Map.Find('z'));
    try
      Map.Add('a', TYAMLScalar.Create('dup'));  // freed by Add; heaptrc checks
      Fail('Duplicate string key');
    except
      on E: EYAMLException do
        AssertEquals('duplicate mapping key "a"', E.Message);
    end;
    try
      Map.Add(TYAMLScalar.Create('b'), TYAMLScalar.Create('dup'));
      Fail('Duplicate node key');
    except
      on E: EYAMLException do ;
    end;
    try
      Map.Add('n', nil);
      Fail('nil value');
    except
      on E: EYAMLException do ;
    end;
    Keys := '';
    for Pair in Map do
      Keys := Keys + Pair.Key;
    AssertEquals('Enumerator', 'bac', Keys);
    AssertTrue('Remove', Map.Remove('a'));
    AssertFalse('Remove missing', Map.Remove('a'));
    Map.Delete(0);
    AssertEquals('After delete', 'c', Map.KeyText[0]);
    try
      Map.Delete(5);
      Fail('Delete out of range');
    except
      on E: EYAMLException do ;
    end;
    Map.Clear;
    AssertEquals('Cleared', 0, Map.Count);
  finally
    Map.Free;
  end;
  { A collection key has no key text }
  Doc := ParseYAML('? [a, b]' + LF + ': v');
  try
    AssertEquals('Complex key text', '', Doc.Root.AsMapping.KeyText[0]);
    AssertEquals('Complex key node', 2, Doc.Root.AsMapping.Keys[0].AsSequence.Count);
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test126_SequenceAPI;
var
  Seq: TYAMLSequence;
  Node: TYAMLNode;
  Text: string;
begin
  Seq := TYAMLSequence.Create;
  try
    AssertEquals('Add index', 0, Seq.Add(TYAMLScalar.Create('b')));
    Seq.Add(TYAMLScalar.Create('d'));
    Seq.Insert(0, TYAMLScalar.Create('a'));
    Seq.Insert(2, TYAMLScalar.Create('c'));
    Text := '';
    for Node in Seq do
      Text := Text + Node.AsString;
    AssertEquals('Order', 'abcd', Text);
    Seq.Delete(1);
    AssertEquals('After delete', 'c', Seq[1].AsString);
    try
      Seq.Insert(9, TYAMLScalar.Create('x'));  // freed by Insert; heaptrc checks
      Fail('Insert out of range');
    except
      on E: EYAMLException do ;
    end;
    try
      Seq[3].AsString;
      Fail('Index out of range');
    except
      on E: EYAMLException do
        AssertEquals('sequence index 3 out of range (count 3)', E.Message);
    end;
    try
      Seq.Add(nil);
      Fail('nil item');
    except
      on E: EYAMLException do ;
    end;
    AssertEquals('Count', 3, Seq.Count);
  finally
    Seq.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test127_NodeMetadata;
var
  Doc: TYAMLDocument;
  Node: TYAMLNode;
begin
  Doc := ParseYAML('a: ''q''' + LF + 'b: [1]' + LF + 'c:' + LF + '  - |' + LF + '    text' + LF);
  try
    Node := Doc.FindPath(['a']);
    AssertEquals('Line', 1, Node.Line);
    AssertEquals('Column', 4, Node.Column);
    AssertEquals('Style', Ord(yssSingleQuoted), Ord(Node.AsScalar.Style));
    AssertTrue('Flow sequence', Doc.GetSequence(['b']).Flow);
    AssertFalse('Block sequence', Doc.GetSequence(['c']).Flow);
    AssertFalse('Block mapping', Doc.Root.AsMapping.Flow);
    AssertEquals('Literal', Ord(yssLiteral), Ord(Doc.FindPath(['c', 0]).AsScalar.Style));
    AssertEquals('Literal text', 'text' + LF, Doc.GetString(['c', 0]));
    AssertEquals('Nested line', 4, Doc.FindPath(['c', 0]).Line);
    AssertEquals('Kind', Ord(ynkMapping), Ord(Doc.Root.Kind));
  finally
    Doc.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test128_DocumentAndStreamOwnership;
var
  Doc: TYAMLDocument;
  Stream: TYAMLStream;
begin
  Doc := TYAMLDocument.Create(TYAMLScalar.Create('old'));
  try
    Doc.Root := TYAMLScalar.Create('new');  // frees 'old'; heaptrc checks
    AssertEquals('new', Doc.Root.AsString);
    Doc.Root := nil;
    AssertEquals('No root', 'd', Doc.GetString([], 'd'));
    AssertNull('No root path', Doc.FindPath([]));
  finally
    Doc.Free;
  end;
  Stream := ParseYAMLAll('a' + LF + '---' + LF + 'b');
  try
    Doc := Stream.Extract(0);
    try
      AssertEquals('Extracted', 'a', Doc.Root.AsString);
      AssertEquals('Remaining', 1, Stream.Count);
      AssertEquals('Shifted', 'b', Stream[0].Root.AsString);
    finally
      Doc.Free;
    end;
  finally
    Stream.Free;
  end;
end;

procedure TYAMLComposerTestCase.Test129_FilesAndStreams;
var
  FileName: string;
  Lines: TStringList;
  Doc: TYAMLDocument;
  Stream: TYAMLStream;
  Source: TStringStream;
begin
  FileName := GetTempDir + 'yaml-fp-test-129.yaml';
  Lines := TStringList.Create;
  try
    Lines.Text := 'name: yaml-fp' + LF + '---' + LF + 'n: 2';
    Lines.SaveToFile(FileName);
  finally
    Lines.Free;
  end;
  try
    Stream := ParseYAMLAllFromFile(FileName);
    try
      AssertEquals('Documents in file', 2, Stream.Count);
      AssertEquals('From file', 'yaml-fp', Stream[0].GetString(['name']));
    finally
      Stream.Free;
    end;
    try
      Doc := ParseYAMLFromFile(FileName);
      Doc.Free;
      Fail('Two documents in a single-document parse');
    except
      on E: EYAMLParserException do ;
    end;
  finally
    DeleteFile(FileName);
  end;
  Source := TStringStream.Create('skip' + 'k: v');
  try
    Source.Position := 4;
    Doc := ParseYAMLFromStream(Source);
    try
      AssertEquals('From stream position', 'v', Doc.GetString(['k']));
    finally
      Doc.Free;
    end;
  finally
    Source.Free;
  end;
  try
    Doc := ParseYAMLFromFile(GetTempDir + 'yaml-fp-missing-file.yaml');
    Doc.Free;
    Fail('Missing file');
  except
    on E: EFOpenError do ;
  end;
end;

procedure TYAMLComposerTestCase.Test130_InvalidInputRaises;
var
  Options: TYAMLParseOptions;
begin
  Options := DefaultYAMLParseOptions;
  { Errors deep inside a tree: the partial tree is freed (heaptrc checks) }
  AssertParseError('a:' + LF + '  b: [1, 2' + LF + '  c: 3', 0, Options);
  AssertParseError('a: &x [1]' + LF + 'b: *y', 2, Options);
  AssertParseError('k: v' + LF + '- item', 2, Options);
  AssertParseError(#$FF#$FE#$00, 0, Options);
end;

initialization
  RegisterTest(TYAMLComposerTestCase);

end.
