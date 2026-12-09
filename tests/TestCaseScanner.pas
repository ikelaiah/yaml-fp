unit TestCaseScanner;

(* Reader and scanner tests, grouped by YAML 1.2.2 chapter.

  Token streams are written compactly, without STREAM-START/STREAM-END:
    BMAP BSEQ BEND        block mapping/sequence start, block end
    ? : - ,               key, value, block entry, flow entry
    [ ] { }               flow collections
    DOC DOCEND            --- and ...
    &name *name           anchor, alias
    TAG(!! str)           tag handle and suffix; TAG(uri) when the handle is empty
    PLAIN(x) SQ(x) DQ(x) LIT(x) FOLD(x)
                          scalars by style; \n, \t and \\ are escaped *)

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, fpcunit, testregistry, YAML.Types, YAML.Reader, YAML.Scanner;

type
  TYAMLReaderTestCase = class(TTestCase)
  published
    { Chapter 5: character set and encodings }
    procedure Test10_UTF8ByteOrderMarkRemoved;
    procedure Test11_UTF16LittleEndianWithBOM;
    procedure Test12_UTF16BigEndianWithoutBOM;
    procedure Test13_UTF32LittleEndianWithBOM;
    procedure Test14_UTF16SurrogatePair;
    procedure Test15_UnpairedSurrogateRejected;
    procedure Test16_InvalidUTF8RejectedWithPosition;
    procedure Test17_ControlCharacterRejected;
    procedure Test18_OverlongUTF8Rejected;
    procedure Test19_EncodingDetection;
  end;

  TYAMLScannerTestCase = class(TTestCase)
  private
    function ScanAll(const AYAML: RawByteString): string;
    procedure AssertTokens(const AYAML: RawByteString; const AExpected: string);
    procedure AssertScanError(const AYAML: RawByteString; ALine: Integer = 0);
  published
    { Chapter 6: structure }
    procedure Test20_EmptyStream;
    procedure Test21_CommentsOnly;
    procedure Test22_BlockMappingIndentation;
    procedure Test23_IndentlessSequenceInMapping;
    procedure Test24_TabIndentationRejected;
    procedure Test25_TabAsSeparator;
    procedure Test26_CommentSeparation;
    procedure Test27_PlainLineFolding;
    procedure Test28_CRLFLineBreaks;
    procedure Test29_InputInUTF16;

    { Chapter 6.8-6.9: directives and node properties }
    procedure Test30_Directives;
    procedure Test31_ReservedDirective;
    procedure Test32_InvalidVersionDirective;
    procedure Test33_PercentInsideDocumentIsContent;
    procedure Test34_AnchorsAndAliases;
    procedure Test35_Tags;
    procedure Test36_InvalidTagsAndAnchors;

    { Chapter 7: flow styles }
    procedure Test40_DoubleQuotedEscapes;
    procedure Test41_DoubleQuotedFolding;
    procedure Test42_SingleQuoted;
    procedure Test43_QuotedScalarErrors;
    procedure Test44_PlainScalarsInFlow;
    procedure Test45_FlowMapping;
    procedure Test46_JSONLikeAdjacentValue;
    procedure Test47_FlowPairInSequence;
    procedure Test48_MultiLineKeyInFlowMapping;
    procedure Test49_FlowIndentationInBlock;

    { Chapter 8.1: block scalars }
    procedure Test50_LiteralScalar;
    procedure Test51_FoldedScalar;
    procedure Test52_Chomping;
    procedure Test53_IndentationIndicator;
    procedure Test54_TopLevelBlockScalarAtColumnZero;
    procedure Test55_BlockScalarErrors;

    { Chapter 8.2: block collections }
    procedure Test60_CompactNestedSequence;
    procedure Test61_CompactMappingInSequence;
    procedure Test62_ExplicitKeys;
    procedure Test63_EmptyValue;
    procedure Test64_BlockStructureErrors;

    { Chapter 9: document stream }
    procedure Test70_MultipleDocuments;
    procedure Test71_DocumentMarkers;
    procedure Test72_BlockScalarEndsAtDocumentMarker;

    { Positions }
    procedure Test80_TokenPositions;
    procedure Test81_ErrorPositions;
  end;

implementation

const
  LF = #10;

{ Helpers }

function Escape(const AText: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(AText) do
    case AText[I] of
      #10: Result := Result + '\n';
      #9: Result := Result + '\t';
      '\': Result := Result + '\\';
    else
      Result := Result + AText[I];
    end;
end;

function TokenText(const AToken: TYAMLToken): string;
const
  StyleNames: array[TYAMLScalarStyle] of string = ('PLAIN', 'SQ', 'DQ', 'LIT', 'FOLD', 'ANY');
begin
  case AToken.Kind of
    ytkVersionDirective: Result := Format('VERSION(%d.%d)', [AToken.Major, AToken.Minor]);
    ytkTagDirective: Result := 'TAGDIR(' + AToken.Handle + ' ' + AToken.Suffix + ')';
    ytkReservedDirective: Result := Trim('RESERVED(' + AToken.Value + ' ' + AToken.Suffix) + ')';
    ytkDocumentStart: Result := 'DOC';
    ytkDocumentEnd: Result := 'DOCEND';
    ytkBlockSequenceStart: Result := 'BSEQ';
    ytkBlockMappingStart: Result := 'BMAP';
    ytkBlockEnd: Result := 'BEND';
    ytkFlowSequenceStart: Result := '[';
    ytkFlowSequenceEnd: Result := ']';
    ytkFlowMappingStart: Result := '{';
    ytkFlowMappingEnd: Result := '}';
    ytkBlockEntry: Result := '-';
    ytkFlowEntry: Result := ',';
    ytkKey: Result := '?';
    ytkValue: Result := ':';
    ytkAlias: Result := '*' + AToken.Value;
    ytkAnchor: Result := '&' + AToken.Value;
    ytkTag:
      if AToken.Handle = '' then
        Result := 'TAG(' + AToken.Suffix + ')'
      else
        Result := 'TAG(' + AToken.Handle + ' ' + AToken.Suffix + ')';
    ytkScalar: Result := StyleNames[AToken.Style] + '(' + Escape(AToken.Value) + ')';
  else
    Result := YAMLTokenKindName(AToken.Kind);
  end;
end;

function TYAMLScannerTestCase.ScanAll(const AYAML: RawByteString): string;
var
  Scanner: TYAMLScanner;
  Token: TYAMLToken;
begin
  Result := '';
  Scanner := TYAMLScanner.Create(AYAML);
  try
    repeat
      Token := Scanner.Next;
      if not (Token.Kind in [ytkStreamStart, ytkStreamEnd]) then
      begin
        if Result <> '' then
          Result := Result + ' ';
        Result := Result + TokenText(Token);
      end;
    until Token.Kind = ytkStreamEnd;
  finally
    Scanner.Free;
  end;
end;

procedure TYAMLScannerTestCase.AssertTokens(const AYAML: RawByteString; const AExpected: string);
begin
  AssertEquals(Escape(AYAML), AExpected, ScanAll(AYAML));
end;

procedure TYAMLScannerTestCase.AssertScanError(const AYAML: RawByteString; ALine: Integer);
var
  Tokens: string;
begin
  try
    Tokens := ScanAll(AYAML);
  except
    on E: EYAMLParserException do
    begin
      if ALine > 0 then
        AssertEquals('Error line for ' + Escape(AYAML) + ' (' + E.Message + ')', ALine, E.Line);
      Exit;
    end;
  end;
  Fail('Expected a scan error for ' + Escape(AYAML) + ' but got: ' + Tokens);
end;

procedure AssertDecodeError(const AData: RawByteString; ALine, AColumn: Integer);
begin
  try
    DecodeYAMLInput(AData);
  except
    on E: EYAMLParserException do
    begin
      if ALine > 0 then
      begin
        TAssert.AssertEquals('Line (' + E.Message + ')', ALine, E.Line);
        TAssert.AssertEquals('Column (' + E.Message + ')', AColumn, E.Column);
      end;
      Exit;
    end;
  end;
  TAssert.Fail('Expected a decode error');
end;

{ TYAMLReaderTestCase }

procedure TYAMLReaderTestCase.Test10_UTF8ByteOrderMarkRemoved;
begin
  AssertEquals('a: 1', DecodeYAMLInput(#$EF#$BB#$BF'a: 1'));
  AssertEquals('Plain UTF-8 is unchanged', 'a: 1', DecodeYAMLInput('a: 1'));
  AssertEquals('Empty input', '', DecodeYAMLInput(''));
end;

procedure TYAMLReaderTestCase.Test11_UTF16LittleEndianWithBOM;
begin
  AssertEquals('a: 1', DecodeYAMLInput(#$FF#$FE'a'#0':'#0' '#0'1'#0));
end;

procedure TYAMLReaderTestCase.Test12_UTF16BigEndianWithoutBOM;
begin
  AssertEquals('a: 1', DecodeYAMLInput(#0'a'#0':'#0' '#0'1'));
end;

procedure TYAMLReaderTestCase.Test13_UTF32LittleEndianWithBOM;
begin
  AssertEquals('a', DecodeYAMLInput(#$FF#$FE#0#0'a'#0#0#0));
  AssertEquals('Big endian, no BOM', 'a', DecodeYAMLInput(#0#0#0'a'));
end;

procedure TYAMLReaderTestCase.Test14_UTF16SurrogatePair;
begin
  { U+1F600 is D83D DE00 in UTF-16 and F0 9F 98 80 in UTF-8 }
  AssertEquals(#$F0#$9F#$98#$80, DecodeYAMLInput(#$FF#$FE#$3D#$D8#$00#$DE));
end;

procedure TYAMLReaderTestCase.Test15_UnpairedSurrogateRejected;
begin
  AssertDecodeError(#$FF#$FE#$3D#$D8'a'#0, 1, 1);
  AssertDecodeError(#$FF#$FE#$00#$DE, 1, 1);
end;

procedure TYAMLReaderTestCase.Test16_InvalidUTF8RejectedWithPosition;
begin
  AssertDecodeError('ok'#10'b: '#$FF, 2, 4);
  AssertDecodeError('a: '#$C3'(', 1, 4);
  AssertDecodeError('truncated '#$E2#$82, 1, 11);
end;

procedure TYAMLReaderTestCase.Test17_ControlCharacterRejected;
begin
  AssertDecodeError('a: '#7, 1, 4);
  AssertDecodeError('a: '#0, 1, 4);
  AssertEquals('Tab, CR and LF are allowed', 'a:'#9'b'#13#10, DecodeYAMLInput('a:'#9'b'#13#10));
end;

procedure TYAMLReaderTestCase.Test18_OverlongUTF8Rejected;
begin
  AssertDecodeError(#$C0#$AF, 1, 1);
  AssertDecodeError(#$E0#$80#$AF, 1, 1);
  AssertDecodeError('UTF-16 surrogate in UTF-8: '#$ED#$A0#$80, 1, 28);
end;

procedure TYAMLReaderTestCase.Test19_EncodingDetection;
var
  BOM: Integer;
begin
  AssertTrue('UTF-8', DetectYAMLEncoding('a', BOM) = yeUTF8);
  AssertEquals(0, BOM);
  AssertTrue('UTF-8 BOM', DetectYAMLEncoding(#$EF#$BB#$BF'a', BOM) = yeUTF8);
  AssertEquals(3, BOM);
  AssertTrue('UTF-16LE', DetectYAMLEncoding('a'#0, BOM) = yeUTF16LE);
  AssertTrue('UTF-16BE', DetectYAMLEncoding(#0'a', BOM) = yeUTF16BE);
  AssertTrue('UTF-32LE', DetectYAMLEncoding('a'#0#0#0, BOM) = yeUTF32LE);
  AssertTrue('UTF-32BE BOM', DetectYAMLEncoding(#0#0#$FE#$FF, BOM) = yeUTF32BE);
  AssertEquals(4, BOM);
end;

{ TYAMLScannerTestCase: chapter 6 }

procedure TYAMLScannerTestCase.Test20_EmptyStream;
begin
  AssertTokens('', '');
  AssertTokens(LF + LF, '');
end;

procedure TYAMLScannerTestCase.Test21_CommentsOnly;
begin
  AssertTokens('# comment' + LF + '  # indented' + LF + #9'# after tab' + LF, '');
end;

procedure TYAMLScannerTestCase.Test22_BlockMappingIndentation;
begin
  AssertTokens('a: 1' + LF + 'b:' + LF + '  c: 2' + LF + 'd: 3',
    'BMAP ? PLAIN(a) : PLAIN(1) ? PLAIN(b) : BMAP ? PLAIN(c) : PLAIN(2) BEND ? PLAIN(d) : PLAIN(3) BEND');
end;

procedure TYAMLScannerTestCase.Test23_IndentlessSequenceInMapping;
begin
  AssertTokens('key:' + LF + '- a' + LF + '- b',
    'BMAP ? PLAIN(key) : - PLAIN(a) - PLAIN(b) BEND');
  AssertTokens('- a' + LF + '- b', 'BSEQ - PLAIN(a) - PLAIN(b) BEND');
end;

procedure TYAMLScannerTestCase.Test24_TabIndentationRejected;
begin
  AssertScanError('a:' + LF + #9'b: c', 2);
  AssertScanError('a:' + LF + #9'b', 2);
  AssertScanError(#9'- a', 1);
  { yaml-test-suite DK95, Y79Y }
  AssertScanError('foo: "bar' + LF + #9'baz"', 2);
  AssertScanError('- [' + LF + #9'foo,' + LF + ' foo' + LF + ' ]', 2);
  AssertScanError('-'#9'-', 1);
  AssertScanError('?'#9'key:', 1);
  AssertScanError('foo: |' + LF + #9 + LF + 'bar: 1', 2);
end;

procedure TYAMLScannerTestCase.Test25_TabAsSeparator;
begin
  AssertTokens('a:'#9'b', 'BMAP ? PLAIN(a) : PLAIN(b) BEND');
  AssertTokens('-'#9'a', 'BSEQ - PLAIN(a) BEND');
  AssertTokens(#9'[a]', '[ PLAIN(a) ]');
  AssertTokens('a: b'#9'# comment', 'BMAP ? PLAIN(a) : PLAIN(b) BEND');
  { A line holding only a tab is blank; tabs may follow indentation spaces }
  AssertTokens('foo: 1' + LF + #9 + LF + 'bar: 2', 'BMAP ? PLAIN(foo) : PLAIN(1) ? PLAIN(bar) : PLAIN(2) BEND');
  AssertTokens('foo: "bar' + LF + '  '#9'baz"', 'BMAP ? PLAIN(foo) : DQ(bar baz) BEND');
  AssertTokens('- foo:'#9' bar', 'BSEQ - BMAP ? PLAIN(foo) : PLAIN(bar) BEND BEND');
end;

procedure TYAMLScannerTestCase.Test26_CommentSeparation;
begin
  AssertTokens('a: b#c', 'BMAP ? PLAIN(a) : PLAIN(b#c) BEND');
  AssertTokens('a: b # c', 'BMAP ? PLAIN(a) : PLAIN(b) BEND');
  AssertScanError('a: "b"#c', 1);
  AssertScanError('[a,#c' + LF + ']', 1);
end;

procedure TYAMLScannerTestCase.Test27_PlainLineFolding;
begin
  AssertTokens('a: b' + LF + '  c' + LF + LF + '  d',
    'BMAP ? PLAIN(a) : PLAIN(b c\nd) BEND');
  AssertTokens('a: b   ' + LF + 'c: d', 'BMAP ? PLAIN(a) : PLAIN(b) ? PLAIN(c) : PLAIN(d) BEND');
end;

procedure TYAMLScannerTestCase.Test28_CRLFLineBreaks;
begin
  AssertTokens('a: 1'#13#10'b: |'#13#10'  x'#13#10,
    'BMAP ? PLAIN(a) : PLAIN(1) ? PLAIN(b) : LIT(x\n) BEND');
  AssertTokens('a: "x'#13#10'  y"', 'BMAP ? PLAIN(a) : DQ(x y) BEND');
end;

procedure TYAMLScannerTestCase.Test29_InputInUTF16;
begin
  AssertTokens(#$FF#$FE'a'#0':'#0' '#0'1'#0, 'BMAP ? PLAIN(a) : PLAIN(1) BEND');
end;

{ Chapter 6.8-6.9 }

procedure TYAMLScannerTestCase.Test30_Directives;
begin
  AssertTokens('%YAML 1.2' + LF + '%TAG !e! tag:example.com,2000:' + LF + '---' + LF + '!e!foo bar',
    'VERSION(1.2) TAGDIR(!e! tag:example.com,2000:) DOC TAG(!e! foo) PLAIN(bar)');
  AssertTokens('%YAML 1.2 # comment' + LF + '---', 'VERSION(1.2) DOC');
  AssertTokens('%TAG ! tag:x,2000:' + LF + '---', 'TAGDIR(! tag:x,2000:) DOC');
end;

procedure TYAMLScannerTestCase.Test31_ReservedDirective;
begin
  AssertTokens('%FOO  bar baz # comment' + LF + '---', 'RESERVED(FOO bar baz) DOC');
end;

procedure TYAMLScannerTestCase.Test32_InvalidVersionDirective;
begin
  AssertScanError('%YAML 1' + LF + '---', 1);
  AssertScanError('%YAML 1.2x' + LF + '---', 1);
  AssertScanError('%YAML 1.2#comment' + LF + '---', 1);
  AssertScanError('%TAG !e tag:x' + LF + '---', 1);
end;

procedure TYAMLScannerTestCase.Test33_PercentInsideDocumentIsContent;
begin
  AssertTokens('---' + LF + 'scalar' + LF + '%YAML 1.2', 'DOC PLAIN(scalar %YAML 1.2)');
end;

procedure TYAMLScannerTestCase.Test34_AnchorsAndAliases;
begin
  AssertTokens('a: &x 1' + LF + 'b: *x',
    'BMAP ? PLAIN(a) : &x PLAIN(1) ? PLAIN(b) : *x BEND');
  AssertTokens('&a a: b' + LF + 'c: *a',
    'BMAP ? &a PLAIN(a) : PLAIN(b) ? PLAIN(c) : *a BEND');
  AssertTokens('[&a x, *a]', '[ &a PLAIN(x) , *a ]');
  AssertTokens('&a: b', '&a: PLAIN(b)');
end;

procedure TYAMLScannerTestCase.Test35_Tags;
begin
  AssertTokens('!!str a', 'TAG(!! str) PLAIN(a)');
  AssertTokens('!<tag:yaml.org,2002:str> a', 'TAG(tag:yaml.org,2002:str) PLAIN(a)');
  AssertTokens('! a', 'TAG(!) PLAIN(a)');
  AssertTokens('!local a', 'TAG(! local) PLAIN(a)');
  AssertTokens('!e%21x a', 'TAG(! e!x) PLAIN(a)');
  AssertTokens('[!!str, a]', '[ TAG(!! str) , PLAIN(a) ]');
end;

procedure TYAMLScannerTestCase.Test36_InvalidTagsAndAnchors;
begin
  AssertScanError('!! a');
  AssertScanError('!<tag:x a');
  AssertScanError('!e%2x a');
  AssertScanError('!!str,a');
  AssertScanError('& a');
  AssertScanError('* a');
end;

{ Chapter 7 }

procedure TYAMLScannerTestCase.Test40_DoubleQuotedEscapes;
begin
  AssertTokens('"a\tb\x41é\U0001F600\n"',
    'DQ(a\tbA' + #$C3#$A9 + #$F0#$9F#$98#$80 + '\n)');
  AssertTokens('"\"\\\/\ \_"', 'DQ("\\/ ' + #$C2#$A0 + ')');
end;

procedure TYAMLScannerTestCase.Test41_DoubleQuotedFolding;
begin
  AssertTokens('"a' + LF + '  b\' + LF + '   c' + LF + LF + ' d"', 'DQ(a bc\nd)');
  AssertTokens('"a  \' + LF + ' b"', 'DQ(a  b)');
end;

procedure TYAMLScannerTestCase.Test42_SingleQuoted;
begin
  AssertTokens('''it''''s''', 'SQ(it''s)');
  AssertTokens('''a' + LF + '  b''', 'SQ(a b)');
  AssertTokens('''\n''', 'SQ(\\n)');
end;

procedure TYAMLScannerTestCase.Test43_QuotedScalarErrors;
begin
  AssertScanError('"abc', 1);
  AssertScanError('"\q"', 1);
  AssertScanError('"\x4"', 1);
  AssertScanError('key: "a' + LF + 'b"', 2);
  AssertScanError('"a"b', 1);
  AssertScanError('---' + LF + '"a' + LF + '---' + LF + '"', 3);
end;

procedure TYAMLScannerTestCase.Test44_PlainScalarsInFlow;
begin
  AssertTokens('[a:b, c d, :e, -f, ?g]',
    '[ PLAIN(a:b) , PLAIN(c d) , PLAIN(:e) , PLAIN(-f) , PLAIN(?g) ]');
end;

procedure TYAMLScannerTestCase.Test45_FlowMapping;
begin
  AssertTokens('{a: 1, b: [x, y]}',
    '{ ? PLAIN(a) : PLAIN(1) , ? PLAIN(b) : [ PLAIN(x) , PLAIN(y) ] }');
  AssertTokens('{a, ? b}', '{ PLAIN(a) , ? PLAIN(b) }');
end;

procedure TYAMLScannerTestCase.Test46_JSONLikeAdjacentValue;
begin
  AssertTokens('{"a":1}', '{ ? DQ(a) : PLAIN(1) }');
  AssertTokens('{a:1}', '{ PLAIN(a:1) }');
end;

procedure TYAMLScannerTestCase.Test47_FlowPairInSequence;
begin
  AssertTokens('[a: b]', '[ ? PLAIN(a) : PLAIN(b) ]');
end;

procedure TYAMLScannerTestCase.Test48_MultiLineKeyInFlowMapping;
begin
  AssertTokens('{ multi' + LF + '  line: value}', '{ ? PLAIN(multi line) : PLAIN(value) }');
end;

procedure TYAMLScannerTestCase.Test49_FlowIndentationInBlock;
begin
  AssertTokens('key: [a,' + LF + ' b]', 'BMAP ? PLAIN(key) : [ PLAIN(a) , PLAIN(b) ] BEND');
  AssertScanError('key: [a,' + LF + 'b]', 2);
end;

{ Chapter 8.1 }

procedure TYAMLScannerTestCase.Test50_LiteralScalar;
begin
  AssertTokens('a: |' + LF + '  line1' + LF + '  line2' + LF,
    'BMAP ? PLAIN(a) : LIT(line1\nline2\n) BEND');
  AssertTokens('a: | # comment' + LF + '  x # not a comment' + LF,
    'BMAP ? PLAIN(a) : LIT(x # not a comment\n) BEND');
end;

procedure TYAMLScannerTestCase.Test51_FoldedScalar;
begin
  AssertTokens('>' + LF + ' folded' + LF + ' line' + LF + LF + ' next' + LF + '   more' + LF + ' last' + LF,
    'FOLD(folded line\nnext\n  more\nlast\n)');
end;

procedure TYAMLScannerTestCase.Test52_Chomping;
begin
  AssertTokens('a: |-' + LF + '  x' + LF + LF + 'b: |+' + LF + '  y' + LF + LF + 'c: |' + LF + '  z' + LF + LF,
    'BMAP ? PLAIN(a) : LIT(x) ? PLAIN(b) : LIT(y\n\n) ? PLAIN(c) : LIT(z\n) BEND');
  { The end of the input ends the last line like a line break (yaml-test-suite L24T) }
  AssertTokens('a: |' + LF + '  no final break', 'BMAP ? PLAIN(a) : LIT(no final break\n) BEND');
  AssertTokens('a: |-' + LF + '  no final break', 'BMAP ? PLAIN(a) : LIT(no final break) BEND');
end;

procedure TYAMLScannerTestCase.Test53_IndentationIndicator;
begin
  AssertTokens('a: |2' + LF + '   x' + LF + '  y' + LF, 'BMAP ? PLAIN(a) : LIT( x\ny\n) BEND');
  AssertTokens('a: >-2' + LF + '   x' + LF + '  y' + LF, 'BMAP ? PLAIN(a) : FOLD( x\ny) BEND');
end;

procedure TYAMLScannerTestCase.Test54_TopLevelBlockScalarAtColumnZero;
begin
  AssertTokens('--- |' + LF + 'foo' + LF, 'DOC LIT(foo\n)');
end;

procedure TYAMLScannerTestCase.Test55_BlockScalarErrors;
begin
  AssertScanError('a: |0' + LF + ' x', 1);
  AssertScanError('a: |' + LF + '    ' + LF + '  x' + LF, 3);
  AssertScanError('a: |x' + LF + ' x', 1);
  AssertScanError('a: |#c' + LF + ' x', 1);
end;

{ Chapter 8.2 }

procedure TYAMLScannerTestCase.Test60_CompactNestedSequence;
begin
  AssertTokens('- - a' + LF + '  - b' + LF + '- c',
    'BSEQ - BSEQ - PLAIN(a) - PLAIN(b) BEND - PLAIN(c) BEND');
end;

procedure TYAMLScannerTestCase.Test61_CompactMappingInSequence;
begin
  AssertTokens('- a: 1' + LF + '  b: 2',
    'BSEQ - BMAP ? PLAIN(a) : PLAIN(1) ? PLAIN(b) : PLAIN(2) BEND BEND');
end;

procedure TYAMLScannerTestCase.Test62_ExplicitKeys;
begin
  AssertTokens('? a' + LF + ': b', 'BMAP ? PLAIN(a) : PLAIN(b) BEND');
end;

procedure TYAMLScannerTestCase.Test63_EmptyValue;
begin
  AssertTokens('a:', 'BMAP ? PLAIN(a) : BEND');
  AssertTokens('a:' + LF + 'b:', 'BMAP ? PLAIN(a) : ? PLAIN(b) : BEND');
end;

procedure TYAMLScannerTestCase.Test64_BlockStructureErrors;
begin
  AssertScanError('a: b: c', 1);
  AssertScanError('a: - b', 1);
  AssertScanError('a: 1' + LF + 'b', 2);
  AssertScanError('a: 1' + LF + 'b' + LF, 2);
  AssertScanError('@foo', 1);
  AssertScanError('`foo', 1);
end;

{ Chapter 9 }

procedure TYAMLScannerTestCase.Test70_MultipleDocuments;
begin
  AssertTokens('a' + LF + '---' + LF + 'b' + LF + '...' + LF + '---' + LF + 'c',
    'PLAIN(a) DOC PLAIN(b) DOCEND DOC PLAIN(c)');
end;

procedure TYAMLScannerTestCase.Test71_DocumentMarkers;
begin
  AssertTokens('--- text', 'DOC PLAIN(text)');
  AssertTokens('---a', 'PLAIN(---a)');
  AssertTokens('...', 'DOCEND');
end;

procedure TYAMLScannerTestCase.Test72_BlockScalarEndsAtDocumentMarker;
begin
  AssertTokens('--- |' + LF + 'a' + LF + '...' + LF, 'DOC LIT(a\n) DOCEND');
end;

{ Positions }

procedure TYAMLScannerTestCase.Test80_TokenPositions;
var
  Scanner: TYAMLScanner;
  Token: TYAMLToken;
begin
  Scanner := TYAMLScanner.Create('a:' + LF + '  b: c');
  try
    repeat
      Token := Scanner.Next;
    until ((Token.Kind = ytkScalar) and (Token.Value = 'b')) or (Token.Kind = ytkStreamEnd);
    AssertEquals('Value', 'b', Token.Value);
    AssertEquals('Start line', 2, Token.StartMark.Line);
    AssertEquals('Start column', 3, Token.StartMark.Column);
    AssertEquals('Start offset', 5, Token.StartMark.Offset);
    AssertEquals('End column', 4, Token.EndMark.Column);
  finally
    Scanner.Free;
  end;
end;

procedure TYAMLScannerTestCase.Test81_ErrorPositions;
begin
  try
    ScanAll('a: "b"#c');
    Fail('Expected an error');
  except
    on E: EYAMLParserException do
    begin
      AssertEquals('Line', 1, E.Line);
      AssertEquals('Column', 7, E.Column);
    end;
  end;
end;

initialization
  RegisterTest(TYAMLReaderTestCase);
  RegisterTest(TYAMLScannerTestCase);

end.
